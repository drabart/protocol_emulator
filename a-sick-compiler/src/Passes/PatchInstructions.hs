-- | Patch abstract home instructions into encodable PE16 instructions.
module Passes.PatchInstructions
  ( patchInstructions
  , li16
  ) where

import Data.Bits ((.&.), shiftR)

import IL.Asm
import Target.PE16.ISA

patchInstructions :: AsmHomes -> Either String [FinalInstr]
patchInstructions = Right . concatMap patchOne . ahCode

patchOne :: HInstr -> [FinalInstr]
patchOne hi = case hi of
  HLabel l -> [FLabel l]
  HLi16 r v -> map FInstr (li16 r v)
  HMov r s -> [FInstr (IAlu Mov r s)]
  HAlu op r s -> [FInstr (IAlu op r s)]
  HCmp a b -> [FInstr (IAlu Cmp a b)]
  HBcc c l -> [FBcc c l]
  HJmp l -> [FJmp l]
  HHalt -> [FInstr IHalt]
  HNop -> [FInstr INop]
  HSlotLoad r slot ->
    if slot <= 7
      then [FInstr (ILw r R15 (-(slot + 1)))]
      else map FInstr (li16 addressScratchReg (slotByteAddress slot))
           ++ [FInstr (ILw r addressScratchReg 0)]
  HSlotStore slot r ->
    if slot <= 7
      then [FInstr (ISw r R15 (-(slot + 1)))]
      else map FInstr (li16 addressScratchReg (slotByteAddress slot))
           ++ [FInstr (ISw r addressScratchReg 0)]

-- | Expand a 16-bit constant into MOVI/MOVH/ORI.
li16 :: Reg -> Int -> [Instr]
li16 r val0 =
  let val = val0 .&. 0xFFFF
      hi = (val `shiftR` 8) .&. 0xFF
      lo = val .&. 0xFF
  in if val <= 0xFF
       then [IMovI r val]
       else if lo == 0
         then [IMovH r hi]
         else [IMovH r hi, IOri r lo]
