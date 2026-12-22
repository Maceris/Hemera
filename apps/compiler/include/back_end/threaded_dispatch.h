#pragma once

#include "llvm/IR/PassManager.h"

namespace hemera {
	/// <summary>
	/// The function attribute the middle end gives a function marked #threaded_dispatch (docs/directives.md).
	/// </summary>
	inline constexpr const char* THREADED_DISPATCH_ATTRIBUTE = "hemera-threaded-dispatch";

	/*
	 * Threads the dispatch of an interpreter's loop, in functions with THREADED_DISPATCH_ATTRIBUTE: where each turn of a
	 * loop starts with some straight-line code (a fetch) and then a switch over many cases, that code is copied to the
	 * end of every case, each copy ending in an indirect jump of its own through a table of the cases' addresses, as C's
	 * computed goto is used. A branch predictor then sees one jump for each case, with its own history, and the jump
	 * back to the loop's start is gone.
	 *
	 * It runs last of the optimizations, when the comparisons a switch is generated as have become LLVM's switch, and
	 * the loop's values are worked out for the loop as a whole. What it can't thread, like a switch of a few cases or a
	 * loop that does too much before it, is left as it is: the function means the same either way.
	 */
	class ThreadedDispatchPass : public llvm::OptionalPassInfoMixin<ThreadedDispatchPass> {
	public:
		llvm::PreservedAnalyses run(llvm::Function& function, llvm::FunctionAnalysisManager& /*analyses*/);
	};
}
