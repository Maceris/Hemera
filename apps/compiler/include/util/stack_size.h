#pragma once

namespace hemera {

	/*
	 * The stack a thread that generates code has, in bytes: 16 MiB. LLVM follows some chains by calling itself, like the
	 * inserts that make a vector of hundreds of lanes, further than the 1 MiB a thread has by default on Windows, or
	 * macOS's 512 KiB. On Windows the linker gives the main thread as much (src/CMakeLists.txt).
	 */
	constexpr unsigned CODE_GENERATION_STACK_BYTES = 16u << 20;
}
