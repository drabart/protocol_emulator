-- | Add the program prelude (stack pointer) and final HALT.
module Passes.PreludeAndConclusion
  ( preludeAndConclusion
  ) where

import IL.Asm
import Passes.PatchInstructions (li16)
import Target.PE16.ISA

preludeAndConclusion :: Int -> [FinalInstr] -> [FinalInstr]
preludeAndConclusion slotCount body =
  prelude ++ ensureHalt body
  where
    prelude
      | slotCount > 0 = map FInstr (li16 R15 stackTop)
      | otherwise = []
    ensureHalt xs =
      case reverse (filter isReal xs) of
        (FInstr IHalt : _) -> xs
        _ -> xs ++ [FInstr IHalt]
    isReal (FInstr _) = True
    isReal _ = False
