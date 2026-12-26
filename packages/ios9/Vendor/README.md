# QuickJS-NG

The MIT-licensed core in QuickJS/ is a source snapshot from
[quickjs-ng/quickjs at f7a7f074](https://github.com/quickjs-ng/quickjs/tree/f7a7f0748a4a9fa05e6efc3a2c9e5c6eaefaba7a).
Only the engine, required tables and headers are compiled. Neither its libc
module, REPL, process functions nor filesystem API is registered in the app.
The engine evaluates the bundled OpenCode code. It never evaluates model text.
The upstream license is included in QuickJS/LICENSE. One local change in
QuickJS/cutils.h uses the Mach monotonic clock on iOS before version 10.
