//! Zig bindings for the FreeRTOS-Kernel.
//!
//! Each `pub fn` here is a thin wrapper around the equivalent C
//! entry point - the macro shorthand from `task.h` / `queue.h` /
//! etc. is recreated in Zig because translate-c skips C macros. The
//! full C surface stays reachable via `c` for anything not surfaced
//! here (e.g. `c.xEventGroupCreate`).
//!
//! Doc comments link to <https://freertos.org> for parameter
//! semantics, blocking behaviour, and ISR rules. Signatures mirror
//! the C ones one-to-one. Type aliases (`TickType`, `BaseType`,
//! `TaskHandle`, ...) re-export the C `*_t` types verbatim.

const std = @import("std");

pub const c = @cImport({
    @cInclude("FreeRTOS.h");
    @cInclude("task.h");
    @cInclude("queue.h");
    @cInclude("semphr.h");
    @cInclude("timers.h");
    @cInclude("event_groups.h");
    @cInclude("stream_buffer.h");
    @cInclude("message_buffer.h");
    // One C-side glue function (`freertos_kernel_yield_from_isr`)
    // bridges the port's `portYIELD_FROM_ISR` macro - body lives in
    // `src/port_glue.c`.
    @cInclude("port_glue.h");
});

// ===== Types =====

pub const TickType = c.TickType_t;
pub const BaseType = c.BaseType_t;
pub const UBaseType = c.UBaseType_t;
pub const TaskHandle = c.TaskHandle_t;
pub const QueueHandle = c.QueueHandle_t;
pub const QueueSetHandle = c.QueueSetHandle_t;
pub const QueueSetMemberHandle = c.QueueSetMemberHandle_t;
pub const SemaphoreHandle = c.SemaphoreHandle_t;
pub const TimerHandle = c.TimerHandle_t;
pub const EventGroupHandle = c.EventGroupHandle_t;
pub const EventBits = c.EventBits_t;
pub const StreamBufferHandle = c.StreamBufferHandle_t;
pub const MessageBufferHandle = c.MessageBufferHandle_t;

/// Callback for `createTask`. The argument is the `parameter` passed
/// at task creation; tasks must never return.
pub const TaskFn = fn (?*anyopaque) callconv(.c) void;

/// Callback for `createTimer`. The handle lets the callback re-arm
/// or interrogate the timer it was fired from.
pub const TimerFn = fn (TimerHandle) callconv(.c) void;

/// Callback for `pendFunctionCall` / `pendFunctionCallFromISR`. The
/// timer service task invokes it once it processes the pending request.
pub const PendedFunction = fn (?*anyopaque, u32) callconv(.c) void;

/// Return value of `schedulerState`. Mirrors FreeRTOS's
/// `taskSCHEDULER_*` macros.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/02-Task-control/01-xTaskGetSchedulerState>
pub const SchedulerState = enum(BaseType) {
    suspended = c.taskSCHEDULER_SUSPENDED,
    not_started = c.taskSCHEDULER_NOT_STARTED,
    running = c.taskSCHEDULER_RUNNING,
};

/// `eNotifyAction` - how `notify` / `notifyFromISR` apply the value
/// to the target task's notification register.
///
/// - `no_action`: signal only, leave value untouched.
/// - `set_bits`: bitwise-OR the value into the register.
/// - `increment`: increment the register (value ignored).
/// - `set_value_with_overwrite`: replace the register unconditionally.
/// - `set_value_without_overwrite`: replace only when no prior
///   notification is pending; otherwise return `pdFAIL`.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/03-Direct-to-task-notifications/02-xTaskNotify>
pub const NotifyAction = enum(c_uint) {
    no_action = c.eNoAction,
    set_bits = c.eSetBits,
    increment = c.eIncrement,
    set_value_with_overwrite = c.eSetValueWithOverwrite,
    set_value_without_overwrite = c.eSetValueWithoutOverwrite,
};

/// Auto-reload mode for `createTimer`. Maps to the `xAutoReload`
/// parameter on `xTimerCreate`.
///
/// - `one_shot`: callback fires once after `period`, then the timer
///   stays dormant until restarted.
/// - `periodic`: callback fires every `period` ticks until stopped.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/05-Software-timers/01-xTimerCreate>
pub const TimerMode = enum { one_shot, periodic };

// ===== Constants =====

// `portMAX_DELAY` resolves to `ULONG_MAX`, which cimport translates
// as `(__LONG_MAX__ * 2) + 1` and overflows `c_long` when the libc
// has a 64-bit `long`. Compute from `TickType` to sidestep.
pub const MAX_DELAY: TickType = std.math.maxInt(TickType);
pub const MIN_STACK_SIZE: u16 = c.configMINIMAL_STACK_SIZE;

pub const pdPASS: BaseType = c.pdPASS;
pub const pdFAIL: BaseType = c.pdFAIL;
pub const pdTRUE: BaseType = c.pdTRUE;
pub const pdFALSE: BaseType = c.pdFALSE;

// Queue-type tags from `queue.h`. Only exposed as macros (translate-c
// skips them). Values are stable across V10 / V11.
const QUEUE_TYPE_BASE: u8 = 0;
const QUEUE_TYPE_MUTEX: u8 = 1;
const QUEUE_TYPE_BINARY_SEMAPHORE: u8 = 3;
const QUEUE_TYPE_RECURSIVE_MUTEX: u8 = 4;
const SEND_TO_BACK: BaseType = 0;
const SEND_TO_FRONT: BaseType = 1;
const QUEUE_OVERWRITE: BaseType = 2;

// ===== Time =====

/// Convert milliseconds to FreeRTOS ticks using `configTICK_RATE_HZ`.
pub fn msToTicks(ms: u32) TickType {
    return (ms * c.configTICK_RATE_HZ) / 1000;
}

/// Tick counter; wraps every `2^(8*sizeof(TickType))` ticks. Task
/// context only.
pub fn tickCount() TickType {
    return c.xTaskGetTickCount();
}

/// ISR-safe `tickCount`.
pub fn tickCountFromISR() TickType {
    return c.xTaskGetTickCountFromISR();
}

// ===== Scheduler =====

/// Start the scheduler. Never returns; the kernel hands control to
/// whichever task has the highest priority once SVC fires.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/04-RTOS-kernel-control/03-vTaskStartScheduler>
pub fn startScheduler() noreturn {
    c.vTaskStartScheduler();
    unreachable;
}

/// Stop the scheduler. Only valid on ports that implement
/// `vPortEndScheduler` (most embedded ports do not).
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/04-RTOS-kernel-control/04-vTaskEndScheduler>
pub fn endScheduler() void {
    c.vTaskEndScheduler();
}

/// Suspend the scheduler (no context switches) until the matching
/// `resumeAll`. Interrupts still fire. Nesting is counted, so
/// balanced suspend/resume pairs work as expected.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/04-RTOS-kernel-control/05-vTaskSuspendAll>
pub fn suspendAll() void {
    c.vTaskSuspendAll();
}

/// Returns `true` if a context switch is required as a result of
/// resuming.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/04-RTOS-kernel-control/06-xTaskResumeAll>
pub fn resumeAll() bool {
    return c.xTaskResumeAll() == pdTRUE;
}

pub fn schedulerState() SchedulerState {
    return @enumFromInt(c.xTaskGetSchedulerState());
}

/// Cooperative yield from task context.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/04-RTOS-kernel-control/00-Kernel-control>
pub fn yield() void {
    c.taskYIELD();
}

/// ISR-side yield gated on the `woken` flag - call at the end of any
/// ISR that wrote into a FreeRTOS primitive via a FromISR call and
/// got back `*woken == pdTRUE`. The port arranges the context switch
/// to happen as the ISR returns. Delegates to the upstream
/// `portYIELD_FROM_ISR(x)` via `src/port_glue.c` so we inherit
/// whatever yield semantics the port author intended.
pub fn yieldFromISR(higher_priority_task_woken: BaseType) void {
    c.freertos_kernel_yield_from_isr(higher_priority_task_woken);
}

// ===== Tasks =====

/// Create a dynamically-allocated task. Returns the handle or `null`
/// on heap exhaustion. `stack_words` is the stack size in *machine
/// words* (not bytes); the FreeRTOS minimum is `MIN_STACK_SIZE`.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/01-Task-creation/01-xTaskCreate>
pub fn createTask(
    func: *const TaskFn,
    name: [*:0]const u8,
    stack_words: u16,
    parameter: ?*anyopaque,
    priority: UBaseType,
) ?TaskHandle {
    var handle: TaskHandle = undefined;
    const ok = c.xTaskCreate(@ptrCast(func), name, stack_words, parameter, priority, &handle);
    return if (ok == pdPASS) handle else null;
}

/// Delete a task. Pass `null` to delete the calling task (the call
/// then never returns from the task's perspective).
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/01-Task-creation/03-vTaskDelete>
pub fn deleteTask(task: ?TaskHandle) void {
    c.vTaskDelete(task);
}

/// Suspend a task (or the current task if `null`). Stays suspended
/// until `resumeTask`.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/02-Task-control/06-vTaskSuspend>
pub fn suspendTask(task: ?TaskHandle) void {
    c.vTaskSuspend(task);
}

/// Resume a suspended task.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/02-Task-control/07-vTaskResume>
pub fn resumeTask(task: TaskHandle) void {
    c.vTaskResume(task);
}

/// ISR-safe `resumeTask`. Returns `true` if the resumed task has a
/// higher priority than the currently running one (caller should
/// then `yieldFromISR(pdTRUE)`).
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/02-Task-control/08-xTaskResumeFromISR>
pub fn resumeFromISR(task: TaskHandle) bool {
    return c.xTaskResumeFromISR(task) == pdTRUE;
}

/// Handle of the calling task.
pub fn currentTask() TaskHandle {
    return c.xTaskGetCurrentTaskHandle();
}

/// Read a task's current priority.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/02-Task-control/04-uxTaskPriorityGet>
pub fn taskPriority(task: ?TaskHandle) UBaseType {
    return c.uxTaskPriorityGet(task);
}

/// Change a task's priority. The scheduler reschedules if the new
/// priority makes another task ready.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/02-Task-control/05-vTaskPrioritySet>
pub fn setTaskPriority(task: ?TaskHandle, priority: UBaseType) void {
    c.vTaskPrioritySet(task, priority);
}

/// Smallest free-stack reading ever observed for `task`, in words.
/// Useful for tuning stack sizes after a stress test.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/03-Task-utilities/04-uxTaskGetStackHighWaterMark>
pub fn stackHighWaterMark(task: ?TaskHandle) UBaseType {
    return c.uxTaskGetStackHighWaterMark(task);
}

// ===== Delays =====

/// Block the calling task for `ticks` ticks. Counted from the call,
/// so accumulated drift is possible across multiple delays - use
/// `delayUntil` for drift-free periodic work.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/02-Task-control/01-vTaskDelay>
pub fn delay(ticks: TickType) void {
    c.vTaskDelay(ticks);
}

pub fn delayMs(ms: u32) void {
    c.vTaskDelay(msToTicks(ms));
}

/// Sleep until `previous_wake.* + period_ticks`. Drift-free
/// fixed-rate loop primitive: pass the same `previous_wake` each
/// iteration; on first use, seed it via `tickCount()`. Returns
/// `true` if the call actually blocked (deadline was in the future);
/// `false` means we overran and the next iteration starts
/// immediately.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/02-Task-control/03-xTaskDelayUntil>
pub fn delayUntil(previous_wake: *TickType, period_ticks: TickType) bool {
    return c.xTaskDelayUntil(previous_wake, period_ticks) == pdTRUE;
}

// ===== Task notifications =====
//
// Notifications are FreeRTOS's lightest-weight signalling primitive:
// every task has a private 32-bit notify value + one binary
// "notified" flag, so callers can use them as binary semaphores,
// counting semaphores, or full event groups without a separate
// kernel object. Prefer them over a queue/semaphore when there's
// exactly one target task.
//
// Overview:
// <https://www.freertos.org/Documentation/02-Kernel/04-API-references/05-Direct-to-task-notifications/00-RTOS-task-notifications>

/// Send a notification. With `.no_action` the value is left
/// untouched and the call just unblocks the target.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/05-Direct-to-task-notifications/04-xTaskNotify>
pub fn notify(task: TaskHandle, value: u32, action: NotifyAction) bool {
    return c.xTaskGenericNotify(
        task,
        c.tskDEFAULT_INDEX_TO_NOTIFY,
        value,
        @intFromEnum(action),
        null,
    ) == pdPASS;
}

/// Send a notification and read back the previous notification value
/// in one atomic call.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/05-Direct-to-task-notifications/05-xTaskNotifyAndQuery>
pub fn notifyAndQuery(
    task: TaskHandle,
    value: u32,
    action: NotifyAction,
    previous_value: *u32,
) bool {
    return c.xTaskGenericNotify(
        task,
        c.tskDEFAULT_INDEX_TO_NOTIFY,
        value,
        @intFromEnum(action),
        previous_value,
    ) == pdPASS;
}

/// ISR-safe `notify`.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/05-Direct-to-task-notifications/07-xTaskNotifyFromISR>
pub fn notifyFromISR(
    task: TaskHandle,
    value: u32,
    action: NotifyAction,
    higher_priority_task_woken: *BaseType,
) bool {
    return c.xTaskGenericNotifyFromISR(
        task,
        c.tskDEFAULT_INDEX_TO_NOTIFY,
        value,
        @intFromEnum(action),
        null,
        higher_priority_task_woken,
    ) == pdPASS;
}

/// ISR-safe `notifyAndQuery`.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/05-Direct-to-task-notifications/06-xTaskNotifyAndQueryFromISR>
pub fn notifyAndQueryFromISR(
    task: TaskHandle,
    value: u32,
    action: NotifyAction,
    previous_value: *u32,
    higher_priority_task_woken: *BaseType,
) bool {
    return c.xTaskGenericNotifyFromISR(
        task,
        c.tskDEFAULT_INDEX_TO_NOTIFY,
        value,
        @intFromEnum(action),
        previous_value,
        higher_priority_task_woken,
    ) == pdPASS;
}

/// "Increment-and-give" shortcut. Equivalent to `notify(task, 0,
/// .increment)` but a hair cheaper - the kernel skips the value
/// argument plumbing.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/05-Direct-to-task-notifications/01-xTaskNotifyGive>
pub fn notifyGive(task: TaskHandle) bool {
    return c.xTaskGenericNotify(
        task,
        c.tskDEFAULT_INDEX_TO_NOTIFY,
        0,
        @intFromEnum(NotifyAction.increment),
        null,
    ) == pdPASS;
}

/// ISR-safe `notifyGive`.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/05-Direct-to-task-notifications/02-vTaskNotifyGiveFromISR>
pub fn notifyGiveFromISR(task: TaskHandle, higher_priority_task_woken: *BaseType) void {
    c.vTaskGenericNotifyGiveFromISR(task, c.tskDEFAULT_INDEX_TO_NOTIFY, higher_priority_task_woken);
}

/// Block on the calling task's notification, treating it as a
/// counting semaphore. Returns the count consumed (0 on timeout).
/// `clear_on_exit`: if true the notify value is zeroed after the
/// call; if false it's decremented.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/05-Direct-to-task-notifications/03-ulTaskNotifyTake>
pub fn notifyTake(clear_on_exit: bool, ticks: TickType) u32 {
    return c.ulTaskGenericNotifyTake(
        c.tskDEFAULT_INDEX_TO_NOTIFY,
        if (clear_on_exit) pdTRUE else pdFALSE,
        ticks,
    );
}

/// Full notification wait: clear `clear_bits_on_entry` on entry,
/// block until notified (or timeout), then clear `clear_bits_on_exit`
/// and write the pre-clear value into `notification_value`. Returns
/// `true` if the wait succeeded (vs timeout).
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/05-Direct-to-task-notifications/08-xTaskNotifyWait>
pub fn notifyWait(
    clear_bits_on_entry: u32,
    clear_bits_on_exit: u32,
    notification_value: *u32,
    ticks: TickType,
) bool {
    return c.xTaskGenericNotifyWait(
        c.tskDEFAULT_INDEX_TO_NOTIFY,
        clear_bits_on_entry,
        clear_bits_on_exit,
        notification_value,
        ticks,
    ) == pdTRUE;
}

/// Clear a task's "notified" flag without consuming the value.
/// Returns `true` if the flag was set going into the call.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/05-Direct-to-task-notifications/09-xTaskNotifyStateClear>
pub fn notifyStateClear(task: ?TaskHandle) bool {
    return c.xTaskGenericNotifyStateClear(task, c.tskDEFAULT_INDEX_TO_NOTIFY) == pdTRUE;
}

// ===== Queues =====
//
// Overview:
// <https://www.freertos.org/Documentation/02-Kernel/04-API-references/06-Queues/00-QueueManagement>

/// Create a queue that holds `length` items of `item_size` bytes each.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/06-Queues/01-xQueueCreate>
pub fn createQueue(length: UBaseType, item_size: UBaseType) ?QueueHandle {
    return c.xQueueGenericCreate(length, item_size, QUEUE_TYPE_BASE);
}

/// Append (copy) an item to the back of the queue. Blocks up to
/// `ticks` if the queue is full.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/06-Queues/05-xQueueSendToBack>
pub fn queueSend(queue: QueueHandle, item: *const anyopaque, ticks: TickType) bool {
    return c.xQueueGenericSend(queue, item, ticks, SEND_TO_BACK) == pdPASS;
}

/// Like `queueSend` but inserts at the head - useful for urgent
/// items that should jump the line.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/06-Queues/07-xQueueSendToFront>
pub fn queueSendToFront(queue: QueueHandle, item: *const anyopaque, ticks: TickType) bool {
    return c.xQueueGenericSend(queue, item, ticks, SEND_TO_FRONT) == pdPASS;
}

/// For length-1 queues only: write `item` unconditionally,
/// overwriting whatever was already there. Common pattern for
/// "latest sensor reading" mailboxes.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/06-Queues/11-xQueueOverwrite>
pub fn queueOverwrite(queue: QueueHandle, item: *const anyopaque) bool {
    return c.xQueueGenericSend(queue, item, 0, QUEUE_OVERWRITE) == pdPASS;
}

/// Pop an item from the front into `*item`. Blocks up to `ticks`
/// if the queue is empty.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/06-Queues/09-xQueueReceive>
pub fn queueReceive(queue: QueueHandle, item: *anyopaque, ticks: TickType) bool {
    return c.xQueueReceive(queue, item, ticks) == pdPASS;
}

/// Read the front item without removing it.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/06-Queues/13-xQueuePeek>
pub fn queuePeek(queue: QueueHandle, item: *anyopaque, ticks: TickType) bool {
    return c.xQueuePeek(queue, item, ticks) == pdPASS;
}

/// ISR-safe `queueSend`.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/06-Queues/06-xQueueSendToBackFromISR>
pub fn queueSendFromISR(
    queue: QueueHandle,
    item: *const anyopaque,
    higher_priority_task_woken: *BaseType,
) bool {
    return c.xQueueGenericSendFromISR(queue, item, higher_priority_task_woken, SEND_TO_BACK) == pdPASS;
}

/// ISR-safe `queueSendToFront`.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/06-Queues/08-xQueueSendToFrontFromISR>
pub fn queueSendToFrontFromISR(
    queue: QueueHandle,
    item: *const anyopaque,
    higher_priority_task_woken: *BaseType,
) bool {
    return c.xQueueGenericSendFromISR(queue, item, higher_priority_task_woken, SEND_TO_FRONT) == pdPASS;
}

/// ISR-safe `queueOverwrite`.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/06-Queues/12-xQueueOverwriteFromISR>
pub fn queueOverwriteFromISR(
    queue: QueueHandle,
    item: *const anyopaque,
    higher_priority_task_woken: *BaseType,
) bool {
    return c.xQueueGenericSendFromISR(queue, item, higher_priority_task_woken, QUEUE_OVERWRITE) == pdPASS;
}

/// ISR-safe `queueReceive`.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/06-Queues/10-xQueueReceiveFromISR>
pub fn queueReceiveFromISR(
    queue: QueueHandle,
    item: *anyopaque,
    higher_priority_task_woken: *BaseType,
) bool {
    return c.xQueueReceiveFromISR(queue, item, higher_priority_task_woken) == pdPASS;
}

/// ISR-safe `queuePeek`.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/06-Queues/14-xQueuePeekFromISR>
pub fn queuePeekFromISR(queue: QueueHandle, item: *anyopaque) bool {
    return c.xQueuePeekFromISR(queue, item) == pdPASS;
}

/// Number of items currently waiting in the queue.
pub fn queueMessagesWaiting(queue: QueueHandle) UBaseType {
    return c.uxQueueMessagesWaiting(queue);
}

/// Number of free slots in the queue.
pub fn queueSpacesAvailable(queue: QueueHandle) UBaseType {
    return c.uxQueueSpacesAvailable(queue);
}

/// Reset a queue to empty. Tasks blocked on it wake with a receive
/// failure. The kernel's return value is documented as obsolete
/// (always pdPASS), so we discard it.
pub fn queueReset(queue: QueueHandle) void {
    _ = c.xQueueGenericReset(queue, pdFALSE);
}

/// Free a queue handle and its backing storage.
pub fn queueDelete(queue: QueueHandle) void {
    c.vQueueDelete(queue);
}

// ===== Queue sets =====
//
// A queue set lets a single task block on multiple
// queues/semaphores at once. Enable via `configUSE_QUEUE_SETS = 1`
// (on by default in this package's FreeRTOSConfig.h).
//
// Overview:
// <https://www.freertos.org/Documentation/02-Kernel/04-API-references/07-Queue-sets/00-RTOS-queue-sets>

/// Create a queue set sized to hold up to `event_queue_length`
/// pending events. The size must equal the sum of all member queue
/// lengths plus the count of semaphore members.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/07-Queue-sets/01-xQueueCreateSet>
pub fn createQueueSet(event_queue_length: UBaseType) ?QueueSetHandle {
    return c.xQueueCreateSet(event_queue_length);
}

/// Add a queue or semaphore to the set. The member must be empty at
/// the time of the call.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/07-Queue-sets/03-xQueueAddToSet>
pub fn addToQueueSet(member: QueueSetMemberHandle, set: QueueSetHandle) bool {
    return c.xQueueAddToSet(member, set) == pdPASS;
}

/// Remove a queue or semaphore from the set. The member must be
/// empty at the time of the call.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/07-Queue-sets/04-xQueueRemoveFromSet>
pub fn removeFromQueueSet(member: QueueSetMemberHandle, set: QueueSetHandle) bool {
    return c.xQueueRemoveFromSet(member, set) == pdPASS;
}

/// Block until one of the members has data; returns the handle to
/// read from (or `null` on timeout). The caller still has to call
/// the appropriate receive/take on the returned member.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/07-Queue-sets/05-xQueueSelectFromSet>
pub fn selectFromQueueSet(set: QueueSetHandle, ticks: TickType) ?QueueSetMemberHandle {
    return c.xQueueSelectFromSet(set, ticks);
}

/// ISR-safe `selectFromQueueSet`. Returns `null` if no member has
/// data.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/07-Queue-sets/06-xQueueSelectFromSetFromISR>
pub fn selectFromQueueSetFromISR(set: QueueSetHandle) ?QueueSetMemberHandle {
    return c.xQueueSelectFromSetFromISR(set);
}

// ===== Semaphores & mutexes =====
//
// All of these are queue objects under the hood; the wrappers thread
// the right type tag through `xQueueGenericCreate` /
// `xQueueCreateMutex`.
//
// Overview:
// <https://www.freertos.org/Documentation/02-Kernel/04-API-references/10-Semaphore-and-Mutexes/00-Semaphores>

/// Binary semaphore. Initial state is empty (first `take` blocks
/// until something `give`s).
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/10-Semaphore-and-Mutexes/01-xSemaphoreCreateBinary>
pub fn createBinarySemaphore() ?SemaphoreHandle {
    return c.xQueueGenericCreate(1, 0, QUEUE_TYPE_BINARY_SEMAPHORE);
}

/// Counting semaphore with `max_count` slots and `initial_count`
/// items already given. `initial_count == max_count` is the
/// "all-resources-available" starting state.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/10-Semaphore-and-Mutexes/04-xSemaphoreCreateCounting>
pub fn createCountingSemaphore(max_count: UBaseType, initial_count: UBaseType) ?SemaphoreHandle {
    return c.xQueueCreateCountingSemaphore(max_count, initial_count);
}

/// Create a mutex. Implements priority inheritance.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/10-Semaphore-and-Mutexes/06-xSemaphoreCreateMutex>
pub fn createMutex() ?SemaphoreHandle {
    return c.xQueueCreateMutex(QUEUE_TYPE_MUTEX);
}

/// Recursive mutex - the holding task may `take` it multiple times
/// without blocking, but must `give` it the same number of times
/// before another task can hold it.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/10-Semaphore-and-Mutexes/08-xSemaphoreCreateRecursiveMutex>
pub fn createRecursiveMutex() ?SemaphoreHandle {
    return c.xQueueCreateMutex(QUEUE_TYPE_RECURSIVE_MUTEX);
}

/// Take a semaphore or mutex. Blocks up to `ticks` if unavailable.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/10-Semaphore-and-Mutexes/12-xSemaphoreTake>
pub fn semaphoreTake(sem: SemaphoreHandle, ticks: TickType) bool {
    return c.xQueueSemaphoreTake(sem, ticks) == pdPASS;
}

/// Give a semaphore or mutex.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/10-Semaphore-and-Mutexes/15-xSemaphoreGive>
pub fn semaphoreGive(sem: SemaphoreHandle) bool {
    return c.xQueueGenericSend(sem, null, 0, SEND_TO_BACK) == pdPASS;
}

/// Take a recursive mutex.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/10-Semaphore-and-Mutexes/14-xSemaphoreTakeRecursive>
pub fn semaphoreTakeRecursive(mutex: SemaphoreHandle, ticks: TickType) bool {
    return c.xQueueTakeMutexRecursive(mutex, ticks) == pdPASS;
}

/// Give a recursive mutex.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/10-Semaphore-and-Mutexes/16-xSemaphoreGiveRecursive>
pub fn semaphoreGiveRecursive(mutex: SemaphoreHandle) bool {
    return c.xQueueGiveMutexRecursive(mutex) == pdPASS;
}

/// ISR-safe `semaphoreTake`.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/10-Semaphore-and-Mutexes/13-xSemaphoreTakeFromISR>
pub fn semaphoreTakeFromISR(sem: SemaphoreHandle, higher_priority_task_woken: *BaseType) bool {
    return c.xQueueReceiveFromISR(sem, null, higher_priority_task_woken) == pdPASS;
}

/// ISR-safe `semaphoreGive`.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/10-Semaphore-and-Mutexes/17-xSemaphoreGiveFromISR>
pub fn semaphoreGiveFromISR(sem: SemaphoreHandle, higher_priority_task_woken: *BaseType) bool {
    return c.xQueueGiveFromISR(sem, higher_priority_task_woken) == pdPASS;
}

/// Counting-semaphore current count.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/10-Semaphore-and-Mutexes/11-uxSemaphoreGetCount>
pub fn semaphoreCount(sem: SemaphoreHandle) UBaseType {
    return c.uxQueueMessagesWaiting(sem);
}

/// Free a semaphore/mutex handle.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/10-Semaphore-and-Mutexes/18-vSemaphoreDelete>
pub fn semaphoreDelete(sem: SemaphoreHandle) void {
    c.vQueueDelete(sem);
}

// ===== Software timers =====
//
// The timer task (created automatically when `configUSE_TIMERS=1`)
// owns callback execution, so callbacks run in task context - not in
// the timer ISR. Tune its priority and stack with
// `configTIMER_TASK_PRIORITY` / `configTIMER_TASK_STACK_DEPTH` in
// `FreeRTOSConfig.h`.
//
// Overview:
// <https://www.freertos.org/Documentation/02-Kernel/04-API-references/11-Software-timers/00-FreeRTOS-Software-Timer-API-Functions>

/// Allocate a software timer. `period_ticks` is the interval (for
/// periodic) or the delay before firing (for one-shot). `callback`
/// fires from the timer task; use `timerId(timer)` to distinguish
/// multiple timers sharing one callback.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/11-Software-timers/01-xTimerCreate>
pub fn createTimer(
    name: [*:0]const u8,
    period_ticks: TickType,
    mode: TimerMode,
    timer_id_value: ?*anyopaque,
    callback: *const TimerFn,
) ?TimerHandle {
    const auto_reload: BaseType = if (mode == .periodic) pdTRUE else pdFALSE;
    return c.xTimerCreate(name, period_ticks, auto_reload, timer_id_value, @ptrCast(callback));
}

/// Start (or re-start) the timer.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/11-Software-timers/04-xTimerStart>
pub fn startTimer(timer: TimerHandle, block_ticks: TickType) bool {
    return c.xTimerGenericCommand(timer, c.tmrCOMMAND_START, tickCount(), null, block_ticks) == pdPASS;
}

/// Stop a running timer.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/11-Software-timers/05-xTimerStop>
pub fn stopTimer(timer: TimerHandle, block_ticks: TickType) bool {
    return c.xTimerGenericCommand(timer, c.tmrCOMMAND_STOP, 0, null, block_ticks) == pdPASS;
}

/// Re-arm a timer back to its full period from now. Behaves like
/// `startTimer` for a stopped timer.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/11-Software-timers/08-xTimerReset>
pub fn resetTimer(timer: TimerHandle, block_ticks: TickType) bool {
    return c.xTimerGenericCommand(timer, c.tmrCOMMAND_RESET, tickCount(), null, block_ticks) == pdPASS;
}

/// Change the period of a running or stopped timer. Starts the
/// timer if it wasn't running.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/11-Software-timers/06-xTimerChangePeriod>
pub fn changeTimerPeriod(timer: TimerHandle, new_period: TickType, block_ticks: TickType) bool {
    return c.xTimerGenericCommand(timer, c.tmrCOMMAND_CHANGE_PERIOD, new_period, null, block_ticks) == pdPASS;
}

/// Free a timer handle.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/11-Software-timers/07-xTimerDelete>
pub fn deleteTimer(timer: TimerHandle, block_ticks: TickType) bool {
    return c.xTimerGenericCommand(timer, c.tmrCOMMAND_DELETE, 0, null, block_ticks) == pdPASS;
}

/// `true` while the timer is armed (started + not yet expired, or
/// periodic and still cycling).
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/11-Software-timers/03-xTimerIsTimerActive>
pub fn timerIsActive(timer: TimerHandle) bool {
    return c.xTimerIsTimerActive(timer) != pdFALSE;
}

/// Read the timer's ID pointer (passed at creation or last
/// `setTimerId`).
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/11-Software-timers/13-pvTimerGetTimerID>
pub fn timerId(timer: TimerHandle) ?*anyopaque {
    return c.pvTimerGetTimerID(timer);
}

/// Overwrite the timer's ID pointer.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/11-Software-timers/15-vTimerSetTimerID>
pub fn setTimerId(timer: TimerHandle, new_id: ?*anyopaque) void {
    c.vTimerSetTimerID(timer, new_id);
}

/// Current period of the timer.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/11-Software-timers/20-xTimerGetPeriod>
pub fn timerPeriod(timer: TimerHandle) TickType {
    return c.xTimerGetPeriod(timer);
}

/// Tick count at which the timer will next expire.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/11-Software-timers/21-xTimerGetExpiryTime>
pub fn timerExpiryTime(timer: TimerHandle) TickType {
    return c.xTimerGetExpiryTime(timer);
}

/// Timer name (as passed to `createTimer`).
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/11-Software-timers/19-pcTimerGetName>
pub fn timerName(timer: TimerHandle) [*:0]const u8 {
    return c.pcTimerGetName(timer);
}

/// Ask the timer service task to call `func(arg1, arg2)` once it
/// dispatches the next timer command. Lets task code defer work to
/// the timer task without spawning one for it.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/11-Software-timers/17-xTimerPendFunctionCall>
pub fn pendFunctionCall(
    func: *const PendedFunction,
    arg1: ?*anyopaque,
    arg2: u32,
    block_ticks: TickType,
) bool {
    return c.xTimerPendFunctionCall(@ptrCast(func), arg1, arg2, block_ticks) == pdPASS;
}

/// ISR-safe `pendFunctionCall`.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/11-Software-timers/18-xTimerPendFunctionCallFromISR>
pub fn pendFunctionCallFromISR(
    func: *const PendedFunction,
    arg1: ?*anyopaque,
    arg2: u32,
    higher_priority_task_woken: *BaseType,
) bool {
    return c.xTimerPendFunctionCallFromISR(@ptrCast(func), arg1, arg2, higher_priority_task_woken) == pdPASS;
}

/// ISR-safe `startTimer`.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/11-Software-timers/09-xTimerStartFromISR>
pub fn startTimerFromISR(timer: TimerHandle, higher_priority_task_woken: *BaseType) bool {
    return c.xTimerGenericCommandFromISR(
        timer,
        c.tmrCOMMAND_START_FROM_ISR,
        tickCountFromISR(),
        higher_priority_task_woken,
        0,
    ) == pdPASS;
}

/// ISR-safe `stopTimer`.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/11-Software-timers/10-xTimerStopFromISR>
pub fn stopTimerFromISR(timer: TimerHandle, higher_priority_task_woken: *BaseType) bool {
    return c.xTimerGenericCommandFromISR(
        timer,
        c.tmrCOMMAND_STOP_FROM_ISR,
        0,
        higher_priority_task_woken,
        0,
    ) == pdPASS;
}

/// ISR-safe `resetTimer`.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/11-Software-timers/12-xTimerResetFromISR>
pub fn resetTimerFromISR(timer: TimerHandle, higher_priority_task_woken: *BaseType) bool {
    return c.xTimerGenericCommandFromISR(
        timer,
        c.tmrCOMMAND_RESET_FROM_ISR,
        tickCountFromISR(),
        higher_priority_task_woken,
        0,
    ) == pdPASS;
}

/// ISR-safe `changeTimerPeriod`.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/11-Software-timers/11-xTimerChangePeriodFromISR>
pub fn changeTimerPeriodFromISR(
    timer: TimerHandle,
    new_period: TickType,
    higher_priority_task_woken: *BaseType,
) bool {
    return c.xTimerGenericCommandFromISR(
        timer,
        c.tmrCOMMAND_CHANGE_PERIOD_FROM_ISR,
        new_period,
        higher_priority_task_woken,
        0,
    ) == pdPASS;
}

// ===== Event groups =====
//
// An event group is 24 bits of one-hot flags tasks can wait on,
// optionally for AND/OR combinations. Cheaper than juggling N
// separate semaphores when several conditions feed one waiter.
//
// Overview:
// <https://www.freertos.org/Documentation/02-Kernel/04-API-references/12-Event-groups-or-flags/00-Event-groups>

/// Allocate an event group.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/12-Event-groups-or-flags/01-xEventGroupCreate>
pub fn createEventGroup() ?EventGroupHandle {
    return c.xEventGroupCreate();
}

/// Block until any/all `bits_to_wait_for` are set, returning the
/// observed bit pattern. `clear_on_exit` decides whether the matched
/// bits are cleared atomically with the wake. `wait_for_all_bits`
/// switches between AND (true) and OR (false) match semantics.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/12-Event-groups-or-flags/04-xEventGroupWaitBits>
pub fn eventGroupWaitBits(
    group: EventGroupHandle,
    bits_to_wait_for: EventBits,
    clear_on_exit: bool,
    wait_for_all_bits: bool,
    ticks: TickType,
) EventBits {
    return c.xEventGroupWaitBits(
        group,
        bits_to_wait_for,
        if (clear_on_exit) pdTRUE else pdFALSE,
        if (wait_for_all_bits) pdTRUE else pdFALSE,
        ticks,
    );
}

/// Set the bits indicated by `bits`. Returns the resulting bit
/// pattern (after any task wake clears).
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/12-Event-groups-or-flags/05-xEventGroupSetBits>
pub fn eventGroupSetBits(group: EventGroupHandle, bits: EventBits) EventBits {
    return c.xEventGroupSetBits(group, bits);
}

/// ISR-safe `eventGroupSetBits`. The work is deferred to the timer
/// service task, so `configUSE_TIMERS` must be enabled.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/12-Event-groups-or-flags/06-xEventGroupSetBitsFromISR>
pub fn eventGroupSetBitsFromISR(
    group: EventGroupHandle,
    bits: EventBits,
    higher_priority_task_woken: *BaseType,
) bool {
    return c.xEventGroupSetBitsFromISR(group, bits, higher_priority_task_woken) == pdPASS;
}

/// Clear the bits indicated by `bits`. Returns the bit pattern
/// before the clear.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/12-Event-groups-or-flags/07-xEventGroupClearBits>
pub fn eventGroupClearBits(group: EventGroupHandle, bits: EventBits) EventBits {
    return c.xEventGroupClearBits(group, bits);
}

/// ISR-safe `eventGroupClearBits`. Like the set variant, this
/// defers to the timer service task.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/12-Event-groups-or-flags/08-xEventGroupClearBitsFromISR>
pub fn eventGroupClearBitsFromISR(group: EventGroupHandle, bits: EventBits) bool {
    return c.xEventGroupClearBitsFromISR(group, bits) == pdPASS;
}

/// Read the current bit pattern without blocking.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/12-Event-groups-or-flags/09-xEventGroupGetBits>
pub fn eventGroupBits(group: EventGroupHandle) EventBits {
    return c.xEventGroupGetBits(group);
}

/// ISR-safe `eventGroupBits`.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/12-Event-groups-or-flags/10-xEventGroupGetBitsFromISR>
pub fn eventGroupBitsFromISR(group: EventGroupHandle) EventBits {
    return c.xEventGroupGetBitsFromISR(group);
}

/// Rendezvous primitive: set `bits_to_set`, then block until every
/// bit in `bits_to_wait_for` is set across all participating tasks.
/// All blocked tasks unblock together once the condition is met.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/12-Event-groups-or-flags/11-xEventGroupSync>
pub fn eventGroupSync(
    group: EventGroupHandle,
    bits_to_set: EventBits,
    bits_to_wait_for: EventBits,
    ticks: TickType,
) EventBits {
    return c.xEventGroupSync(group, bits_to_set, bits_to_wait_for, ticks);
}

/// Free an event group handle.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/12-Event-groups-or-flags/03-vEventGroupDelete>
pub fn eventGroupDelete(group: EventGroupHandle) void {
    c.vEventGroupDelete(group);
}

// ===== Stream buffers =====
//
// Byte-oriented one-producer/one-consumer FIFO. Cheaper than a queue
// when you're moving variable-length byte streams (e.g. a UART RX
// stream) and don't need item-granularity copies.
//
// Overview:
// <https://www.freertos.org/Documentation/02-Kernel/04-API-references/08-Stream-buffers/00-RTOS-stream-buffer-API>

/// Allocate a stream buffer. `trigger_level_bytes` is the smallest
/// payload that wakes a blocked reader (1 disables the gating).
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/08-Stream-buffers/01-xStreamBufferCreate>
pub fn createStreamBuffer(size_bytes: usize, trigger_level_bytes: usize) ?StreamBufferHandle {
    return c.xStreamBufferCreate(size_bytes, trigger_level_bytes);
}

/// Push up to `data.len` bytes. Blocks up to `ticks` if the buffer
/// is full; returns the number of bytes actually written (may be
/// less than `data.len`).
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/08-Stream-buffers/03-xStreamBufferSend>
pub fn streamBufferSend(buf: StreamBufferHandle, data: []const u8, ticks: TickType) usize {
    return c.xStreamBufferSend(buf, data.ptr, data.len, ticks);
}

/// Pull up to `out.len` bytes. Returns the number actually read
/// (0 on timeout).
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/08-Stream-buffers/05-xStreamBufferReceive>
pub fn streamBufferReceive(buf: StreamBufferHandle, out: []u8, ticks: TickType) usize {
    return c.xStreamBufferReceive(buf, out.ptr, out.len, ticks);
}

/// ISR-safe `streamBufferSend`.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/08-Stream-buffers/04-xStreamBufferSendFromISR>
pub fn streamBufferSendFromISR(
    buf: StreamBufferHandle,
    data: []const u8,
    higher_priority_task_woken: *BaseType,
) usize {
    return c.xStreamBufferSendFromISR(buf, data.ptr, data.len, higher_priority_task_woken);
}

/// ISR-safe `streamBufferReceive`.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/08-Stream-buffers/06-xStreamBufferReceiveFromISR>
pub fn streamBufferReceiveFromISR(
    buf: StreamBufferHandle,
    out: []u8,
    higher_priority_task_woken: *BaseType,
) usize {
    return c.xStreamBufferReceiveFromISR(buf, out.ptr, out.len, higher_priority_task_woken);
}

/// Number of bytes currently buffered.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/08-Stream-buffers/08-xStreamBufferBytesAvailable>
pub fn streamBufferBytesAvailable(buf: StreamBufferHandle) usize {
    return c.xStreamBufferBytesAvailable(buf);
}

/// Free space in the buffer, in bytes.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/08-Stream-buffers/09-xStreamBufferSpacesAvailable>
pub fn streamBufferSpacesAvailable(buf: StreamBufferHandle) usize {
    return c.xStreamBufferSpacesAvailable(buf);
}

/// Change the trigger level (minimum read size that wakes a blocked
/// reader).
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/08-Stream-buffers/10-xStreamBufferSetTriggerLevel>
pub fn streamBufferSetTriggerLevel(buf: StreamBufferHandle, trigger_level_bytes: usize) bool {
    return c.xStreamBufferSetTriggerLevel(buf, trigger_level_bytes) == pdTRUE;
}

/// Empty the buffer. Returns `true` if nothing was blocked on it.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/08-Stream-buffers/11-xStreamBufferReset>
pub fn streamBufferReset(buf: StreamBufferHandle) bool {
    return c.xStreamBufferReset(buf) == pdPASS;
}

pub fn streamBufferIsEmpty(buf: StreamBufferHandle) bool {
    return c.xStreamBufferIsEmpty(buf) == pdTRUE;
}

pub fn streamBufferIsFull(buf: StreamBufferHandle) bool {
    return c.xStreamBufferIsFull(buf) == pdTRUE;
}

/// Free a stream-buffer handle.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/08-Stream-buffers/07-vStreamBufferDelete>
pub fn streamBufferDelete(buf: StreamBufferHandle) void {
    c.vStreamBufferDelete(buf);
}

// ===== Message buffers =====
//
// Variable-length-message variant of a stream buffer: each send /
// receive transfers one whole message, length-prefixed inside the
// buffer. Single-producer / single-consumer.
//
// Overview:
// <https://www.freertos.org/Documentation/02-Kernel/04-API-references/09-Message-buffers/00-RTOS-message-buffer-API>

/// Allocate a message buffer with `size_bytes` of raw storage
/// (per-message overhead is `sizeof(size_t)`).
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/09-Message-buffers/01-xMessageBufferCreate>
pub fn createMessageBuffer(size_bytes: usize) ?MessageBufferHandle {
    return c.xMessageBufferCreate(size_bytes);
}

/// Push one message. Blocks up to `ticks` if the buffer can't fit
/// it. Returns the number of bytes written (0 if rejected).
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/09-Message-buffers/03-xMessageBufferSend>
pub fn messageBufferSend(buf: MessageBufferHandle, msg: []const u8, ticks: TickType) usize {
    return c.xMessageBufferSend(buf, msg.ptr, msg.len, ticks);
}

/// Pull one message into `out` (which must be large enough for the
/// next message). Returns the number of bytes read (0 on timeout or
/// if the next message is too large for `out`).
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/09-Message-buffers/05-xMessageBufferReceive>
pub fn messageBufferReceive(buf: MessageBufferHandle, out: []u8, ticks: TickType) usize {
    return c.xMessageBufferReceive(buf, out.ptr, out.len, ticks);
}

/// ISR-safe `messageBufferSend`.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/09-Message-buffers/04-xMessageBufferSendFromISR>
pub fn messageBufferSendFromISR(
    buf: MessageBufferHandle,
    msg: []const u8,
    higher_priority_task_woken: *BaseType,
) usize {
    return c.xMessageBufferSendFromISR(buf, msg.ptr, msg.len, higher_priority_task_woken);
}

/// ISR-safe `messageBufferReceive`.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/09-Message-buffers/06-xMessageBufferReceiveFromISR>
pub fn messageBufferReceiveFromISR(
    buf: MessageBufferHandle,
    out: []u8,
    higher_priority_task_woken: *BaseType,
) usize {
    return c.xMessageBufferReceiveFromISR(buf, out.ptr, out.len, higher_priority_task_woken);
}

/// Free space in the buffer, in bytes (not messages).
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/09-Message-buffers/08-xMessageBufferSpacesAvailable>
pub fn messageBufferSpacesAvailable(buf: MessageBufferHandle) usize {
    return c.xMessageBufferSpacesAvailable(buf);
}

/// Empty the buffer. Returns `true` if nothing was blocked on it.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/09-Message-buffers/09-xMessageBufferReset>
pub fn messageBufferReset(buf: MessageBufferHandle) bool {
    return c.xMessageBufferReset(buf) == pdPASS;
}

pub fn messageBufferIsEmpty(buf: MessageBufferHandle) bool {
    return c.xMessageBufferIsEmpty(buf) == pdTRUE;
}

pub fn messageBufferIsFull(buf: MessageBufferHandle) bool {
    return c.xMessageBufferIsFull(buf) == pdTRUE;
}

/// Free a message-buffer handle.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/09-Message-buffers/07-vMessageBufferDelete>
pub fn messageBufferDelete(buf: MessageBufferHandle) void {
    c.vMessageBufferDelete(buf);
}

// ===== Critical sections =====
//
// On most ports these macros mask interrupts up to
// `configMAX_SYSCALL_INTERRUPT_PRIORITY` (or, on cores without
// configurable priorities like Cortex-M0, all configurable IRQs).
// Keep the body short - long critical sections destroy interrupt
// latency.
//
// Overview:
// <https://www.freertos.org/Documentation/02-Kernel/04-API-references/04-RTOS-kernel-control/01-taskENTER_CRITICAL_taskEXIT_CRITICAL>

/// Task-context critical section. Pair with `exitCritical`. Calls
/// the port's `vPortEnterCritical` directly - ports whose
/// `portENTER_CRITICAL` is pure inline asm (RISC-V) compile-error
/// here instead of linking against an undefined symbol.
pub fn enterCritical() void {
    if (comptime @hasDecl(c, "vPortEnterCritical")) {
        c.vPortEnterCritical();
    } else {
        @compileError("freertos_kernel.enterCritical: this port's portENTER_CRITICAL " ++
            "is inline asm with no callable symbol; expand the macro yourself.");
    }
}

pub fn exitCritical() void {
    if (comptime @hasDecl(c, "vPortExitCritical")) {
        c.vPortExitCritical();
    } else {
        @compileError("freertos_kernel.exitCritical: this port's portEXIT_CRITICAL " ++
            "is inline asm with no callable symbol; expand the macro yourself.");
    }
}

/// ISR-context critical section. Returns the previous mask state;
/// pass it back to `exitCriticalFromISR` to restore.
///
/// API: <https://www.freertos.org/Documentation/02-Kernel/04-API-references/04-RTOS-kernel-control/02-taskENTER_CRITICAL_FROM_ISR_taskEXIT_CRITICAL_FROM_ISR>
pub fn enterCriticalFromISR() UBaseType {
    return c.taskENTER_CRITICAL_FROM_ISR();
}

pub fn exitCriticalFromISR(saved: UBaseType) void {
    c.taskEXIT_CRITICAL_FROM_ISR(saved);
}
