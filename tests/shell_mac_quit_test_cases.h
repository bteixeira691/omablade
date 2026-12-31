// Quit and Apple Event termination regression tests for libs/ui/mac/shell_mac.m (#1629).
// Included by tests/shell_mac_test.m so each test file stays within the 800-line budget.
#include <spawn.h>
#include <sys/time.h>
#include <sys/wait.h>

extern char **environ;

@interface QuitSpyPanel : NSPanel
@property (nonatomic, assign) int orderFrontCount;
@property (nonatomic, assign) int makeKeyCount;
@end

@implementation QuitSpyPanel
- (void)orderFrontRegardless {
    self.orderFrontCount++;
}
- (void)makeKeyAndOrderFront:(id)sender {
    (void)sender;
    self.makeKeyCount++;
}
@end

static void reset_quit_test_state(void) {
    resume_suspended_quit_events();
    atomic_store_explicit(&g_quit_requested, false, memory_order_release);
    atomic_store_explicit(&g_launch_ae_checked, false, memory_order_release);
}

static uint32_t drain_quit_events(uint64_t h) {
    HostEvent ev[16];
    uint32_t quits = 0u;
    for (uint64_t n; (n = blood_ui_poll(h, 0, ev, 16)) > 0;) {
        for (uint64_t i = 0; i < n; i++) {
            if (ev[i].kind == 10u) quits++;
        }
    }
    return quits;
}

static QuitSpyPanel *make_quit_spy_panel(void) {
    QuitSpyPanel *p = [[QuitSpyPanel alloc] initWithContentRect:NSMakeRect(0, 0, 120, 60)
                                                      styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
                                                        backing:NSBackingStoreBuffered
                                                          defer:YES];
    p.releasedWhenClosed = NO;
    return p;
}

static double quit_test_now_ms(void) {
    struct timeval tv;
    gettimeofday(&tv, NULL);
    return (double)tv.tv_sec * 1000.0 + (double)tv.tv_usec / 1000.0;
}

static void run_quit_ae_child(void) {
    alarm(5);
    register_quit_ae_atexit();
    g_app_delegate = [[UiAppDelegate alloc] init];
    [NSApp setDelegate:g_app_delegate];
    [NSApp finishLaunching];
    g_app_inited = true;

    uint64_t h = blood_ui_open(120, 60, (const uint8_t *)"quit-ae", 7,
                               UI_WINDOW_HEADLESS_DAEMON | UI_WINDOW_SCALE_1X | UI_WINDOW_START_HIDDEN);
    assert(h != 0);
    MacShell *s = shell_for_handle(h);
    QuitSpyPanel *spy = make_quit_spy_panel();
    s->headless = false;
    s->is_panel = true;
    s->window = spy;

    // One non-blocking poll registers the Apple Event port before signaling the parent.
    HostEvent ev[16];
    (void)blood_ui_poll(h, 0, ev, 16);

    const char *fd_env = getenv("SB_QUIT_AE_READY_FD");
    assert(fd_env != NULL);
    int ready_fd = atoi(fd_env);
    const char msg[] = "READY\n";
    ssize_t wr = write(ready_fd, msg, sizeof(msg) - 1u);
    assert(wr == (ssize_t)(sizeof(msg) - 1u));
    close(ready_fd);

    bool saw_quit = false;
    for (int i = 0; i < 20 && !saw_quit; i++) {
        uint64_t n = blood_ui_poll(h, 200, ev, 16);
        for (uint64_t j = 0; j < n; j++) {
            if (ev[j].kind == 10u) saw_quit = true;
        }
    }
    assert(saw_quit);
    assert(atomic_load_explicit(&g_quit_requested, memory_order_acquire));
    pthread_mutex_lock(&g_quit_ae_mu);
    uint32_t suspended = g_quit_ae_count;
    pthread_mutex_unlock(&g_quit_ae_mu);
    assert(suspended == 1u);

    // A show requested while quitting must never order the panel front.
    assert(blood_ui_set_visible(h, 1) == 1u);
    assert(!atomic_load_explicit(&s->visible, memory_order_acquire));
    assert(spy.orderFrontCount == 0 && spy.makeKeyCount == 0);

    // Simulate async host shutdown; the sender's kAEWaitReply must stay blocked until exit(0).
    usleep(200 * 1000);
    s->window = nil;
    s->headless = true;
    blood_ui_close(h);
    exit(0);
}

static void test_quit_ae_subprocess_waits_for_shutdown(void) {
    char **argv = *_NSGetArgv();
    assert(argv && argv[0]);

    int pfd[2] = { -1, -1 };
    assert(pipe(pfd) == 0);

    posix_spawn_file_actions_t fa;
    assert(posix_spawn_file_actions_init(&fa) == 0);
    assert(posix_spawn_file_actions_addclose(&fa, pfd[0]) == 0);

    char fd_buf[32];
    snprintf(fd_buf, sizeof(fd_buf), "%d", pfd[1]);
    setenv("SB_QUIT_AE_READY_FD", fd_buf, 1);

    char *child_argv[] = { argv[0], (char *)"--quit-ae-child", NULL };
    pid_t cpid = 0;
    int sp = posix_spawn(&cpid, argv[0], &fa, NULL, child_argv, environ);
    unsetenv("SB_QUIT_AE_READY_FD");
    posix_spawn_file_actions_destroy(&fa);
    close(pfd[1]);
    assert(sp == 0 && cpid > 0);

    char buf[16] = { 0 };
    ssize_t rd = read(pfd[0], buf, sizeof(buf) - 1u);
    close(pfd[0]);
    assert(rd > 0 && strncmp(buf, "READY", 5) == 0);

    NSAppleEventDescriptor *target = [NSAppleEventDescriptor descriptorWithProcessIdentifier:cpid];
    NSAppleEventDescriptor *ae = [NSAppleEventDescriptor appleEventWithEventClass:kCoreEventClass
                                                                          eventID:kAEQuitApplication
                                                                 targetDescriptor:target
                                                                         returnID:kAutoGenerateReturnID
                                                                    transactionID:kAnyTransactionID];
    AEDesc reply = { typeNull, NULL };
    double t0 = quit_test_now_ms();
    OSStatus st = AESendMessage(ae.aeDesc, &reply, kAEWaitReply | kAENeverInteract, 300);
    double dt = quit_test_now_ms() - t0;

    if (st == errAEEventNotPermitted || st == procNotFound) {
        // Headless environment without Apple Event delivery: terminate child cleanly and skip IPC timing.
        kill(cpid, SIGKILL);
        int status = 0;
        (void)waitpid(cpid, &status, 0);
        AEDisposeDesc(&reply);
        printf("shell_mac_test: skipped quit AE IPC timing (st=%d)\n", (int)st);
        return;
    }

    SInt32 err_num = 0;
    DescType actual = typeNull;
    Size actual_sz = 0;
    OSErr ge = AEGetParamPtr(&reply, keyErrorNumber, typeSInt32, &actual, &err_num, sizeof(err_num), &actual_sz);
    assert(st == noErr);
    assert(reply.descriptorType == typeAppleEvent);
    assert(ge != noErr || err_num == noErr);
    assert(dt >= 150.0);
    AEDisposeDesc(&reply);

    int status = 0;
    assert(waitpid(cpid, &status, 0) == cpid);
    assert(WIFEXITED(status) && WEXITSTATUS(status) == 0);
}

static void test_quit_lifecycle(void) {
    int argc = *_NSGetArgc();
    char **argv = *_NSGetArgv();
    for (int i = 1; i < argc; i++) {
        if (strcmp(argv[i], "--quit-ae-child") == 0) run_quit_ae_child();
    }

    UiAppDelegate *del = [[UiAppDelegate alloc] init];
    reset_quit_test_state();

    // 1. Zero live shells: applicationShouldTerminate: returns NSTerminateNow immediately.
    assert([del applicationShouldTerminate:NSApp] == NSTerminateNow);
    assert(atomic_load_explicit(&g_quit_requested, memory_order_acquire));

    // 2. Quit requested before blood_ui_open: starts hidden and immediately delivers Quit (10).
    uint64_t early = blood_ui_open(120, 60, (const uint8_t *)"early-quit", 10,
                                   UI_WINDOW_HEADLESS_DAEMON | UI_WINDOW_SCALE_1X);
    assert(early != 0);
    assert(!atomic_load_explicit(&shell_for_handle(early)->visible, memory_order_acquire));
    assert(drain_quit_events(early) == 1u);
    blood_ui_close(early);

    // 3. Only closing shells left: applicationShouldTerminate: returns NSTerminateNow.
    reset_quit_test_state();
    uint64_t h = blood_ui_open(120, 60, (const uint8_t *)"quit", 4,
                               UI_WINDOW_HEADLESS_DAEMON | UI_WINDOW_SCALE_1X | UI_WINDOW_START_HIDDEN);
    assert(h != 0);
    uint32_t slot = (uint32_t)(h & 0xFFFFFFFFu) - 1u;
    g_shell_closing[slot] = true;
    assert([del applicationShouldTerminate:NSApp] == NSTerminateNow);
    g_shell_closing[slot] = false;
    assert(drain_quit_events(h) == 0u);

    // 4. Live shell: [NSApp terminate:nil] must not deadlock and delivers Quit (10).
    reset_quit_test_state();
    id<NSApplicationDelegate> prev_del = NSApp.delegate;
    NSApp.delegate = del;
    alarm(3);
    [NSApp terminate:nil];
    alarm(0);
    NSApp.delegate = prev_del;
    assert(atomic_load_explicit(&g_quit_requested, memory_order_acquire));
    assert(drain_quit_events(h) == 1u);

    // 5. While g_quit_requested is set, showing/focusing/reopening never orders the panel front.
    MacShell *s = shell_for_handle(h);
    QuitSpyPanel *spy = make_quit_spy_panel();
    s->headless = false;
    s->is_panel = true;
    s->window = spy;
    assert(blood_ui_set_visible(0, 1) == 0u);
    assert(blood_ui_set_visible(h, 1) == 1u);
    assert(!atomic_load_explicit(&s->visible, memory_order_acquire));
    s->no_key = true;
    assert(blood_ui_set_visible(h, 1) == 1u);
    s->no_key = false;
    s->activating = true;
    assert(blood_ui_set_visible(h, 1) == 1u);
    s->activating = false;
    focus_nonactivating_panel(s);
    focus_window(s);
    assert([del applicationShouldHandleReopen:NSApp hasVisibleWindows:NO] == NO);
    assert(spy.orderFrontCount == 0 && spy.makeKeyCount == 0 && !spy.isVisible);
    assert(s->inbox_head == s->inbox_tail);

    // 5b. First show before blood_ui_poll peeks once and suppresses orderFront if quit fires.
    // Drain any queued NSEvent first so nextEventMatchingMask: enters the default run loop, and
    // schedule via CFRunLoopPerformBlock (synchronous on the run-loop pass, unlike GCD's port).
    while ([NSApp nextEventMatchingMask:NSEventMaskAny
                              untilDate:[NSDate distantPast]
                                 inMode:NSDefaultRunLoopMode
                                dequeue:YES] != nil) {}
    reset_quit_test_state();
    bool prev_inited = g_app_inited;
    g_app_inited = true;
    CFRunLoopPerformBlock(CFRunLoopGetMain(), kCFRunLoopDefaultMode, ^{ (void)fan_out_quit(); });
    CFRunLoopWakeUp(CFRunLoopGetMain());
    assert(blood_ui_set_visible(h, 1) == 1u);
    g_app_inited = prev_inited;
    assert(atomic_load_explicit(&g_launch_ae_checked, memory_order_acquire));
    assert(atomic_load_explicit(&g_quit_requested, memory_order_acquire));
    assert(!atomic_load_explicit(&s->visible, memory_order_acquire));
    assert(spy.orderFrontCount == 0 && spy.makeKeyCount == 0 && !spy.isVisible);
    assert(drain_quit_events(h) == 1u);

    // 6. cmdQuit: delivers Quit (10) and blood_ui_close tears down cleanly.
    reset_quit_test_state();
    s->window = nil;
    s->headless = true;
    [del cmdQuit:nil];
    assert(atomic_load_explicit(&g_quit_requested, memory_order_acquire));
    assert(drain_quit_events(h) == 1u);
    blood_ui_close(h);

    // 7. Real kAEQuitApplication stays suspended until process exit (no early userCanceledErr).
    reset_quit_test_state();
    test_quit_ae_subprocess_waits_for_shutdown();
    reset_quit_test_state();
}
