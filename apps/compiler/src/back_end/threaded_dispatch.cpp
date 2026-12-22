#include "back_end/threaded_dispatch.h"

#include <algorithm>
#include <cstdint>
#include <utility>
#include <vector>

#include "llvm/ADT/SetVector.h"
#include "llvm/ADT/SmallPtrSet.h"
#include "llvm/ADT/SmallVector.h"
#include "llvm/Analysis/LoopInfo.h"
#include "llvm/Analysis/ValueTracking.h"
#include "llvm/IR/Constants.h"
#include "llvm/IR/Dominators.h"
#include "llvm/IR/Function.h"
#include "llvm/IR/IRBuilder.h"
#include "llvm/IR/Instructions.h"
#include "llvm/IR/Module.h"
#include "llvm/IR/ValueHandle.h"
#include "llvm/Support/KnownBits.h"
#include "llvm/Transforms/Utils/Cloning.h"
#include "llvm/Transforms/Utils/Local.h"
#include "llvm/Transforms/Utils/PromoteMemToReg.h"
#include "llvm/Transforms/Utils/ValueMapper.h"

namespace hemera {

	// Fewer cases than this aren't worth a table and the copies
	static constexpr unsigned MINIMUM_CASES = 8;
	// The most entries a table has, and how many times its cases it may be
	static constexpr uint64_t MAXIMUM_TABLE = 1024;
	static constexpr uint64_t MAXIMUM_SPARSITY = 4;
	// The most instructions copied to the end of each case, and the most copies
	static constexpr unsigned MAXIMUM_PREFIX = 48;
	// The most instructions of an end that cases share, copied to each of them before the dispatch
	static constexpr unsigned MAXIMUM_TAIL = 12;
	static constexpr size_t MAXIMUM_COPIES = 512;

	// A loop's dispatch: the blocks from where a turn starts to the one ending in the switch, each going on to the next.
	struct Dispatch {
		std::vector<llvm::BasicBlock*> chain;
		/*
		 * Ends that several cases share, each a short block that goes straight on to the chain or to another of them:
		 * where cases ended alike, the optimizer made one block of their ends
		 */
		llvm::SetVector<llvm::BasicBlock*> tails;
		llvm::SwitchInst* over = nullptr;
	};

	// How many instructions copying a block copies, or more than MAXIMUM_PREFIX if it can't be copied.
	static unsigned copied_size(const llvm::BasicBlock& block) {
		unsigned count = 0;
		for (const llvm::Instruction& each : block) {
			if (llvm::isa<llvm::PHINode>(each)) {
				continue;
			}
			if (const auto* call = llvm::dyn_cast<llvm::CallBase>(&each)) {
				if (call->cannotDuplicate() || call->isConvergent()) {
					return MAXIMUM_PREFIX + 1;
				}
			}
			// A token can't go through memory, as what's used past its block does here
			if (each.getType()->isTokenTy() || llvm::isa<llvm::AllocaInst>(each) || each.isEHPad()) {
				return MAXIMUM_PREFIX + 1;
			}
			++count;
		}
		return count;
	}

	// The dispatch of the loop a switch is in, its chain empty if the switch doesn't start the loop's turns.
	static Dispatch dispatch_of(llvm::SwitchInst* over, const llvm::LoopInfo& loops, const llvm::DominatorTree& dominators) {
		Dispatch result;
		llvm::Loop* loop = loops.getLoopFor(over->getParent());
		if (loop == nullptr || over->getNumCases() < MINIMUM_CASES) {
			return result;
		}
		std::vector<llvm::BasicBlock*> chain{ over->getParent() };
		while (chain.front() != loop->getHeader()) {
			llvm::BasicBlock* block = chain.front();
			llvm::BasicBlock* before = dominators.getNode(block)->getIDom()->getBlock();
			/*
			 * Code before the switch may branch off, as to handle a hook, and come back to the block after it; the
			 * branch's other side isn't copied. But it has to go straight on too, or a copy would soon join the original
			 */
			if (loops.getLoopFor(before) != loop || !llvm::is_contained(llvm::successors(before), block)
				|| !llvm::isa<llvm::UncondBrInst, llvm::CondBrInst>(before->getTerminator())) {
				return result;
			}
			chain.insert(chain.begin(), before);
		}
		unsigned size = 0;
		for (llvm::BasicBlock* block : chain) {
			size += copied_size(*block);
		}
		if (size > MAXIMUM_PREFIX) {
			return result;
		}
		// One block the cases all go through on the way back to the header, as LLVM makes for a loop, is part of it
		while (true) {
			llvm::BasicBlock* latch = nullptr;
			bool one = true;
			for (llvm::BasicBlock* before : llvm::predecessors(chain.front())) {
				if (loop->contains(before) && before != latch) {
					one = one && latch == nullptr;
					latch = before;
				}
			}
			if (!one || latch == nullptr || llvm::is_contained(chain, latch) || latch->hasNPredecessors(1)
				|| loops.getLoopFor(latch) != loop || !llvm::isa<llvm::UncondBrInst>(latch->getTerminator())
				|| size + copied_size(*latch) > MAXIMUM_PREFIX) {
				break;
			}
			size += copied_size(*latch);
			chain.insert(chain.begin(), latch);
		}
		std::vector<llvm::BasicBlock*> looking{ chain.front() };
		while (!looking.empty()) {
			llvm::BasicBlock* block = looking.back();
			looking.pop_back();
			for (llvm::BasicBlock* before : llvm::predecessors(block)) {
				if (!llvm::is_contained(chain, before) && dominators.dominates(chain.back(), before) && !before->hasNPredecessors(1)
					&& loops.getLoopFor(before) == loop && llvm::isa<llvm::UncondBrInst>(before->getTerminator())
					&& copied_size(*before) <= MAXIMUM_TAIL && result.tails.insert(before)) {
					looking.push_back(before);
				}
			}
		}
		result.chain = std::move(chain);
		result.over = over;
		return result;
	}

	/*
	 * Put every value that crosses the chain's edges in a stack slot, so its blocks can be copied and jumped to
	 * without phis to mend; the slots are promoted back to values once they have been.
	 */
	static std::vector<llvm::AllocaInst*> demote(const Dispatch& dispatch) {
		std::vector<llvm::AllocaInst*> slots;
		llvm::SetVector<llvm::PHINode*> phis;
		std::vector<llvm::BasicBlock*> copied = dispatch.chain;
		copied.insert(copied.end(), dispatch.tails.begin(), dispatch.tails.end());
		for (llvm::BasicBlock* block : copied) {
			for (llvm::PHINode& phi : block->phis()) {
				phis.insert(&phi);
			}
			for (llvm::BasicBlock* after : llvm::successors(block)) {
				for (llvm::PHINode& phi : after->phis()) {
					phis.insert(&phi);
				}
			}
		}
		for (llvm::PHINode* phi : phis) {
			if (llvm::AllocaInst* slot = llvm::DemotePHIToStack(phi)) {
				slots.push_back(slot);
			}
		}
		std::vector<llvm::Instruction*> crossing;
		for (llvm::BasicBlock* block : copied) {
			for (llvm::Instruction& each : *block) {
				if (each.isUsedOutsideOfBlock(block)) {
					crossing.push_back(&each);
				}
			}
		}
		for (llvm::Instruction* each : crossing) {
			if (llvm::AllocaInst* slot = llvm::DemoteRegToStack(*each)) {
				slots.push_back(slot);
			}
		}
		return slots;
	}

	/*
	 * Replace a switch, and each copy of it, with a load from one table of its destinations' addresses and an indirect
	 * jump there. Each has a jump of its own rather than a branch to one they share, as clang makes for computed goto:
	 * the code generator merges the equal ends of blocks that branch to the same place, which would undo the copies.
	 */
	static void through_table(std::vector<llvm::SwitchInst*>& switches) {
		llvm::SwitchInst* first = switches.front();
		llvm::Function& function = *first->getFunction();
		llvm::Module& module = *function.getParent();
		const llvm::DataLayout& layout = module.getDataLayout();
		llvm::LLVMContext& context = function.getContext();
		auto* type = llvm::cast<llvm::IntegerType>(first->getCondition()->getType());
		llvm::APInt low = first->case_begin()->getCaseValue()->getValue();
		llvm::APInt high = low;
		for (const auto& each : first->cases()) {
			low = llvm::APIntOps::umin(low, each.getCaseValue()->getValue());
			high = llvm::APIntOps::umax(high, each.getCaseValue()->getValue());
		}
		const llvm::APInt span = high - low;
		if (span.uge(MAXIMUM_TABLE - 1) || span.getZExtValue() / MAXIMUM_SPARSITY > first->getNumCases()) {
			return;
		}
		uint64_t entries = span.getZExtValue() + 1;
		/*
		 * Any other value goes to the default. If what the value is masked with keeps it within a table a little longer,
		 * like an opcode of 7 bits, the rest of the entries are the default's, and it needs no check; else one more is,
		 * which what's past the cases is clamped to
		 */
		bool clamped = !first->defaultDestUnreachable();
		if (clamped) {
			const llvm::KnownBits known = llvm::computeKnownBits(first->getCondition(), layout);
			const llvm::APInt most = known.getMaxValue();
			if (low.isZero() && most.ult(MAXIMUM_TABLE) && most.getZExtValue() / MAXIMUM_SPARSITY <= first->getNumCases()) {
				entries = std::max(entries, most.getZExtValue() + 1);
				clamped = false;
			}
			else {
				entries += 1;
			}
		}
		std::vector<llvm::Constant*> addresses(entries, llvm::BlockAddress::get(&function, first->getDefaultDest()));
		llvm::SetVector<llvm::BasicBlock*> destinations;
		for (const auto& each : first->cases()) {
			addresses[(each.getCaseValue()->getValue() - low).getZExtValue()] = llvm::BlockAddress::get(&function, each.getCaseSuccessor());
			destinations.insert(each.getCaseSuccessor());
		}
		// With the default unreachable, no value picks its entries, but the table still names it
		destinations.insert(first->getDefaultDest());
		llvm::PointerType* pointer = llvm::PointerType::get(context, 0);
		auto* table_type = llvm::ArrayType::get(pointer, entries);
		auto* table = new llvm::GlobalVariable(module, table_type, true, llvm::GlobalValue::PrivateLinkage,
			llvm::ConstantArray::get(table_type, addresses), "dispatch");
		table->setUnnamedAddr(llvm::GlobalValue::UnnamedAddr::Global);

		llvm::IRBuilder<> builder(first);
		llvm::Type* index_type = layout.getIndexType(pointer);
		for (llvm::SwitchInst* each : switches) {
			builder.SetInsertPoint(each);
			llvm::Value* index = each->getCondition();
			if (!low.isZero()) {
				index = builder.CreateSub(index, llvm::ConstantInt::get(type, low));
			}
			// Where the last entry's index doesn't fit the type, no value reaches past the cases
			if (clamped && llvm::isUIntN(type->getBitWidth(), entries - 1)) {
				index = builder.CreateBinaryIntrinsic(llvm::Intrinsic::umin, index, llvm::ConstantInt::get(type, entries - 1));
			}
			index = builder.CreateZExtOrTrunc(index, index_type);
			llvm::Value* entry = builder.CreateInBoundsGEP(table_type, table, { llvm::ConstantInt::get(index_type, 0), index });
			llvm::LoadInst* address = builder.CreateLoad(pointer, entry);
			address->setMetadata(llvm::LLVMContext::MD_invariant_load, llvm::MDNode::get(context, {}));
			llvm::IndirectBrInst* jump = builder.CreateIndirectBr(address, static_cast<unsigned>(destinations.size()));
			for (llvm::BasicBlock* destination : destinations) {
				jump->addDestination(destination);
			}
			each->eraseFromParent();
		}
	}

	static void thread(llvm::Function& function, const Dispatch& dispatch) {
		std::vector<llvm::AllocaInst*> slots = demote(dispatch);
		const std::vector<llvm::BasicBlock*>& chain = dispatch.chain;
		llvm::BasicBlock* start = chain.front();
		llvm::LLVMContext& context = function.getContext();

		auto goes_on = [&](llvm::BasicBlock* block) {
			return block == start || dispatch.tails.contains(block);
		};
		// A case that does nothing goes straight on; its edge gets a block, for a copy to go in
		llvm::SetVector<llvm::BasicBlock*> empty;
		for (llvm::BasicBlock* after : llvm::successors(chain.back())) {
			if (goes_on(after)) {
				empty.insert(after);
			}
		}
		for (llvm::BasicBlock* after : empty) {
			llvm::BasicBlock* nothing = llvm::BasicBlock::Create(context, "case", &function);
			llvm::UncondBrInst::Create(after, nothing)->setDebugLoc(dispatch.over->getDebugLoc());
			dispatch.over->replaceSuccessorWith(after, nothing);
		}
		// Each edge out of a case and on to the next turn, but not what enters the loop: the header's, if it's the start
		llvm::DominatorTree dominators(function);
		llvm::SetVector<std::pair<llvm::BasicBlock*, llvm::BasicBlock*>> edges;
		auto edges_to = [&](llvm::BasicBlock* block) {
			for (llvm::BasicBlock* before : llvm::predecessors(block)) {
				if (!llvm::is_contained(chain, before) && !dispatch.tails.contains(before) && dominators.dominates(chain.back(), before)
					&& !llvm::isa<llvm::IndirectBrInst>(before->getTerminator())) {
					edges.insert({ before, block });
				}
			}
		};
		edges_to(start);
		for (llvm::BasicBlock* tail : dispatch.tails) {
			edges_to(tail);
		}
		std::vector<llvm::SwitchInst*> switches{ dispatch.over };
		if (edges.size() <= MAXIMUM_COPIES) {
			for (const auto& [before, first] : edges) {
				llvm::ValueToValueMapTy map;
				llvm::SmallVector<llvm::BasicBlock*, 8> path;
				for (llvm::BasicBlock* tail = first; tail != start; tail = tail->getSingleSuccessor()) {
					path.push_back(tail);
				}
				path.append(chain.begin(), chain.end());
				llvm::SmallVector<llvm::BasicBlock*, 8> copies;
				for (llvm::BasicBlock* block : path) {
					llvm::BasicBlock* copy = llvm::CloneBasicBlock(block, map, ".next", &function);
					map[block] = copy;
					copies.push_back(copy);
				}
				llvm::remapInstructionsInBlocks(copies, map);
				before->getTerminator()->replaceSuccessorWith(first, copies.front());
				switches.push_back(llvm::cast<llvm::SwitchInst>(copies.back()->getTerminator()));
			}
		}
		if (switches.size() > 1) {
			through_table(switches);
		}
		// What's jumped past now, like a block every case went through
		llvm::removeUnreachableBlocks(function);
		dominators.recalculate(function);
		std::vector<llvm::AllocaInst*> promotable;
		std::copy_if(slots.begin(), slots.end(), std::back_inserter(promotable), [](llvm::AllocaInst* slot) {
			return llvm::isAllocaPromotable(slot);
		});
		llvm::PromoteMemToReg(promotable, dominators);
	}

	llvm::PreservedAnalyses ThreadedDispatchPass::run(llvm::Function& function, llvm::FunctionAnalysisManager& /*analyses*/) {
		if (function.isDeclaration() || !function.hasFnAttribute(THREADED_DISPATCH_ATTRIBUTE)) {
			return llvm::PreservedAnalyses::all();
		}
		// Threading one can remove another with the block it's in, which clears its handle
		std::vector<llvm::WeakVH> found;
		for (llvm::BasicBlock& block : function) {
			if (auto* over = llvm::dyn_cast<llvm::SwitchInst>(block.getTerminator())) {
				found.emplace_back(over);
			}
		}
		bool changed = false;
		for (const llvm::WeakVH& handle : found) {
			auto* over = llvm::cast_or_null<llvm::SwitchInst>(static_cast<llvm::Value*>(handle));
			if (over == nullptr) {
				continue;
			}
			// Worked out again for each, as threading one moves blocks
			llvm::DominatorTree dominators(function);
			llvm::LoopInfo loops(dominators);
			if (!dominators.isReachableFromEntry(over->getParent())) {
				continue;
			}
			const Dispatch dispatch = dispatch_of(over, loops, dominators);
			if (dispatch.over != nullptr) {
				thread(function, dispatch);
				changed = true;
			}
		}
		return changed ? llvm::PreservedAnalyses::none() : llvm::PreservedAnalyses::all();
	}
}
