# process

在 tap 里执行子进程并**拿到输出**。对标 Rust 的 `std::process::Command`。

`std.sys.system()` 只返回退出码，`popen` 只能单向且拿不到分离的 stderr ——
这个包把 stdout / stderr 分成两路捕获，**不经过 shell**（程序名和参数逐项交给系统 API，
空格、引号、中文路径都不用自己拼）。

平台差异收在 Runtime 里：POSIX 走 `fork + execvp + pipe + poll`，Windows 走
`CreateProcessW + CreatePipe + PeekNamedPipe`。所以同一份 tap 代码在 Linux / macOS /
Windows 上行为一致，`.tp` 里没有平台分支。

## 用法

```tap
import command;

fn main(): i32 {
    let cmd: Command = command.new("sh");
    cmd = command.arg(cmd, "-c");
    cmd = command.arg(cmd, "echo out; echo err >&2; exit 3");
    cmd = command.env(cmd, "LC_ALL", "C");
    cmd = command.current_dir(cmd, "/tmp");

    let result: Result<Output, String> = command.output(cmd);
    match (result) {
        Result.Ok(value) => {
            print("exit=%d\n", value.status);
            print("out=%s", value.stdout);
            print("err=%s", value.stderr);
        }
        Result.Err(reason) => {
            print("failed: %s\n", reason);
        }
    }
    return 0;
}
```

注意写法是 `command.arg(cmd, "-c")` 而不是 `cmd.arg("-c")`：tap 目前不支持在
表达式上调用方法，只有标识符接收者可以（`arr.push(x)` 行，`obj.field.push(x)` 不行）。

## API

| 函数 | 说明 |
|---|---|
| `new(program)` | 构造。`program` 按 `PATH` 查找（`execvp` 语义） |
| `arg(cmd, value)` | 追加一个参数 |
| `args(cmd, values)` | 追加一组参数（`Vec<String>`） |
| `env(cmd, key, value)` | 设置环境变量（覆盖已有值，父进程其余变量保留） |
| `current_dir(cmd, path)` | 子进程的工作目录（相对路径按当前目录解析，两平台一致） |
| `output(cmd)` | 执行并等待，返回 `Result<Output, String>` |
| `status_inherit(cmd)` | 执行并等待，继承标准流以实时显示子进程输出，返回退出码 |
| `status(cmd)` | 捕获并丢弃输出，只返回退出码 |

`Output` 有三个字段：`status: i32`（退出码）、`stdout: String`、`stderr: String`。

`Result.Err` 只覆盖**启动失败**（管道 / 内存这类基础设施错误）。命令不存在不算 Err ——
约定退出码是 `127`，你会在 `status` 里看到它。

## 限制

- **不支持 stdin 重定向**。子进程继承父进程的 stdin。
- **信号**：POSIX 上被信号杀死的进程 `status` 返回 `-1`（Rust 返回 `None`，tap 没有
  Option）。Windows 没有信号概念，子进程用异常状态（NTSTATUS `0xC0000000` 以上）结束时
  同样归一化成 `-1`；但 MSYS / Cygwin 的程序是自己「模拟」信号退出的，那边拿到的是普通
  退出码，不会是 `-1`。
- **需要带 process ABI 的 tap Runtime**（`__tap_process_*`，见 `tap/docs/runtime.md`
  的「子进程 ABI」）。旧版 tap 编译会报 `undefined symbol: __tap_process_run`。

## 实现要点

- **参数表是 `'\0'` 分隔的扁平 String**，不是 C 的 `char **`。C 侧没有「String 数组」
  这种 ABI（16 字节结构体在 Win64 上按 byval/sret 走，和 LLVM 裸聚合对不上），而扁平表
  可以在 tap 侧用 `StringBuilder` 拼、C 侧按 `length` 走字节（`String` 允许内嵌 NUL）。
  约定：每个元素后面补一个 `'\0'`，末尾那个空段不计入 —— 所以 `"a\0"` 一个参数、
  `"a\0\0"` 两个（第二个是空串）。空参数靠这条规则才能表达。
- **两路输出必须同时读**。顺序读（先读完 stdout 再读 stderr）在子进程往 stderr 写超过
  管道缓冲（通常 64 KB）时会死锁：子进程阻塞在 `write`，父进程还在等 stdout 的 EOF。
  POSIX 用 `poll` 报可读的那一路；Windows 用 `PeekNamedPipe` 轮询两路的可读字节数，
  语义对齐。`tests/06-large-output.tp` 两路各写 12000 行做回归。
- **程序不存在统一报 127**。POSIX 是子进程 `execvp` 失败后 `_exit(127)`，Windows 的
  `CreateProcess` 失败发生在父进程 —— 不手工对齐，同一段代码两端行为就不同了。
- **Windows 侧全程 W 版 API**。`CreateProcessW` 收 UTF-16 命令行、`CreatePipe` 拿句柄；
  tap 的 `String` 是 UTF-8，转码在 Runtime 里做一次。用 A 版的话，中文目录下的
  `tapm install` 会把路径按 GBK 传给 git，直接传错。
- **`lpCurrentDirectory` 必须是绝对路径**。POSIX 的 `chdir` 接受相对路径，Windows 侧
  先用 `GetFullPathNameW` 解析，`git -C packages/foo` 这类相对目录用法才和 POSIX 一致。

## 运行测试

用例是普通 tap 文件（每个有自己的 `main`，返回 0 表示通过），用 **`tapm test`** 跑 ——
和其他 tap 包一样，扫描 / 隔离 / 统计都在包管理器里：

```sh
tapm test                                   # tapm、tap 都在 PATH 上
TAPM=/path/to/tapm TAP=/path/to/tap tapm test
```

Windows 上直接双击或运行 `tapm-test.bat`：它只做一件事 —— 把开发用的
`..\tapm\build\tapm.exe` / `..\tap\build\tap.exe` 找出来塞进 `TAPM` / `TAP`，
剩下的扫描、隔离、统计仍然交给 `tapm test`。

```bat
tapm-test.bat            :: 全部用例
tapm-test.bat 03         :: 只跑名字含 03 的用例
```

`tapm test` 负责发现 `tests/*.tp`、跳过 `lib.tp`（断言库）、给每个用例配
`TAP_MODULE_PATH=tests:src`（POSIX；Windows 是 `;`）并在临时目录里隔离运行。

用例需要 PATH 上有 `sh`（它们用 `sh -c` 造输出，跟实现无关）。Windows 上装
MSYS2 / Cygwin 就有。
