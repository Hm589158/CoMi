# Prevent diagnostic logging from retaining its mutex

Priority: high. A logger must remain usable when it observes an application error or warning.

Both ErrLogger callbacks used an inline conditional with `mutex.unlock()` on the same line as the conditional suite. Below the 40-line history cap, unlocking was skipped. Godot Mutex is recursive, so another acquisition on the same thread can hide the retained lock; logging from another engine thread can then block indefinitely.

The callbacks now release the mutex unconditionally, outside the bounded-buffer conditional. Severity, history size, overlay behavior and saved diagnostic format are preserved.

## Reproduction and validation

```sh
godot --headless --path . --script tools/diagnostic_logger_test.gd
```

The test calls both callbacks and uses a separate reader thread with nonblocking `Mutex.try_lock()` to verify release. It does not rely on acquiring a recursive mutex on its owning thread. The original source fails both release checks. The corrected source passes six checks, including 400 calls from two threads, a 40-entry bounded buffer and ignored ordinary output.

To compare an original file saved outside the checkout, the test accepts its absolute path after `--`. It releases a lock left by the buggy callback before exiting, so an expected failure does not hang the test runner.

This addresses a demonstrated cross-thread deadlock risk. It does not claim to fix unrelated GDScript resource-retention warnings at engine shutdown.
