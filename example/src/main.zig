//! Worked freertos_kernel example: blink + UART parser + software
//! timer + task notification. Board-agnostic - search for `// TODO:`
//! to find the spots that need real wiring.
//!
//! Cross-compiled per target by `example/build.zig` to prove the
//! kernel + bindings build cleanly. The freestanding `_start` shim
//! below gives the freestanding linker an entry symbol; hosted
//! targets (Posix simulator) call `main` through libc instead.
const builtin = @import("builtin");
const freertos = @import("freertos_kernel");

pub fn main() void {
    runApp();
}

comptime {
    // Freestanding: tiny `_start` shim. Hosted: libc startup calls
    // `main` directly.
    if (builtin.os.tag == .freestanding) {
        @export(&freestandingStart, .{ .name = "_start" });
    }
    // AArch64 portASM.S references the application's vector table +
    // top-level IRQ handler. Weak stubs let the example link; real
    // silicon supplies the strong definitions.
    if (builtin.cpu.arch == .aarch64 or builtin.cpu.arch == .aarch64_be) {
        @export(&_freertos_vector_table, .{ .name = "_freertos_vector_table", .linkage = .weak });
        @export(&vApplicationIRQHandler, .{ .name = "vApplicationIRQHandler", .linkage = .weak });
    }
}

const _freertos_vector_table: u32 = 0;
fn vApplicationIRQHandler(_: u32) callconv(.c) void {}

fn freestandingStart() callconv(.c) noreturn {
    runApp();
    while (true) {}
}

var rx_queue: freertos.QueueHandle = undefined;
var running_semaphore: freertos.SemaphoreHandle = undefined;
var blink_task: freertos.TaskHandle = undefined;

// ===== Board glue =====
//
// TODO: wire `ledToggle` to a GPIO pin and `uartPutc` to the board's
// TX path.
//
// The Cortex-M ports compile `SVC_Handler` / `PendSV_Handler` /
// `SysTick_Handler` directly under their CMSIS-standard names in
// `port.c` / `portasm.c`. The application's vector table has to
// point those three slots at those symbols (`extern fn SVC_Handler()`
// in your startup code grabs the kernel's definitions). On other
// ports the names differ; see the upstream port's `portmacro.h`.

fn ledToggle() void {
    // TODO: toggle a GPIO pin.
}

fn uartPutc(_: u8) void {
    // TODO: busy-wait on TX-empty, then write the byte.
}

fn uartPuts(s: []const u8) void {
    for (s) |c| uartPutc(c);
}

// TODO: an ISR for whichever UART feeds rx_queue.
export fn UART_IRQHandler() callconv(.c) void {
    var byte: u8 = 0; // TODO: read the actual RDR
    var woken: freertos.BaseType = freertos.pdFALSE;
    _ = freertos.queueSendFromISR(rx_queue, &byte, &woken);
    freertos.yieldFromISR(woken);
}

// ===== Tasks =====

fn blinkTask(_: ?*anyopaque) callconv(.c) void {
    while (true) {
        // Wait for the 1 Hz tick timer to notify us, then blink.
        _ = freertos.notifyTake(true, freertos.MAX_DELAY);
        ledToggle();
    }
}

fn parserTask(_: ?*anyopaque) callconv(.c) void {
    var c: u8 = 0;
    uartPuts("> ");
    while (true) {
        if (!freertos.queueReceive(rx_queue, &c, freertos.MAX_DELAY)) continue;
        switch (c) {
            'g' => {
                _ = freertos.semaphoreGive(running_semaphore);
                uartPuts("running\r\n> ");
            },
            's' => {
                _ = freertos.semaphoreTake(running_semaphore, 0);
                uartPuts("stopped\r\n> ");
            },
            else => {
                uartPutc(c);
                uartPutc('\r');
                uartPutc('\n');
                uartPuts("> ");
            },
        }
    }
}

// ===== Software timer =====

fn tickTimerCallback(_: freertos.TimerHandle) callconv(.c) void {
    // Wake the blink task via a task notification. If `running` is
    // empty (parser issued 's'), skip the wake so the LED holds.
    if (freertos.semaphoreTake(running_semaphore, 0)) {
        _ = freertos.notifyGive(blink_task);
        _ = freertos.semaphoreGive(running_semaphore);
    }
}

// ===== Entry =====

fn runApp() void {
    // TODO: clocks, GPIO + UART setup, vector table install.

    // Create the IPC primitives *before* enabling any interrupt that
    // touches them - a stray byte arriving between enabling RXNE and
    // createQueue would fire the ISR with an undefined handle and
    // hard-fault the MCU.
    rx_queue = freertos.createQueue(32, @sizeOf(u8)) orelse @panic("queue alloc");
    running_semaphore = freertos.createBinarySemaphore() orelse @panic("sem alloc");
    _ = freertos.semaphoreGive(running_semaphore);

    blink_task = freertos.createTask(&blinkTask, "blink", freertos.MIN_STACK_SIZE, null, 1) orelse @panic("task alloc");
    _ = freertos.createTask(&parserTask, "parser", 256, null, 2) orelse @panic("task alloc");

    const tick_timer = freertos.createTimer(
        "tick",
        freertos.msToTicks(1000),
        .periodic,
        null,
        &tickTimerCallback,
    ) orelse @panic("timer alloc");
    _ = freertos.startTimer(tick_timer, 0);

    freertos.startScheduler();
}
