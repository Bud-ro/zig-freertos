# freertos_kernel example

A self-contained Zig project that consumes the `freertos_kernel`
package. Cross-compiles the same `src/main.zig` (blink + UART parser
+ software timer + task notification) against five FreeRTOS ports so
anyone porting the package to a new board has a worked reference
covering the common primitives:

| Task / object  | Purpose                                                        |
| -------------- | -------------------------------------------------------------- |
| `blinkTask`    | LED heartbeat driven by `tickTimer`.                           |
| `parserTask`   | Blocks on a queue fed from an IRQ; toggles `running_semaphore`.|
| `tickTimer`    | 1 Hz software timer; uses `notifyGive` to wake `blinkTask`.    |

The example doesn't assume any specific MCU. To run on real
hardware, provide the board glue: startup code, linker script, vector
table, a UART driver, and an LED pin. `// TODO` comments in
`src/main.zig` mark every spot that needs a wiring decision.

## Build

```sh
zig build                     # builds every target below
zig build cortex-m0plus       # ARMv6-M default
zig build cortex-m85          # Armv8.1-M Mainline (auto-detects FPU + MVE)
zig build aarch64-cortex-a53  # ARMv8-A AArch64 with stub GIC macros
zig build riscv32             # RV32IMAC + CLINT
zig build posix               # Linux x86_64-musl simulator
```

Each step is a dedicated `addExecutable` in `build.zig` that
constructs a `std.Target.Query` for its arch and passes the matching
`freertos_kernel.Config` to `addFreertosKernelModule`. Read the
per-target functions in `build.zig` to see what each port needs
(FPU/MVE features for M85, GIC stub macros for AArch64, CLINT
addresses for RISC-V, `port_subdir` override for Posix, and so on).

Output ELFs land in `zig-out/<target>/freertos_example_<target>`.
