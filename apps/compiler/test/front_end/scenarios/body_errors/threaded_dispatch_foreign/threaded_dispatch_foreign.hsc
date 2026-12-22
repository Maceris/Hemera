package threaded_dispatch_foreign

KERNEL32 :: #library("kernel32")

// A foreign function has no loop here to thread
GetTickCount #foreign(KERNEL32) #threaded_dispatch : fn() -> u32 : ---
