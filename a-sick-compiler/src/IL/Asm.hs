-- | Target-level abstract PE16 assembly ILs.
module IL.Asm
  ( VReg(..)
  , SlotId
  , Home(..)
  , AInstr(..)
  , Asm(..)
  , HInstr(..)
  , AsmHomes(..)
  , FinalInstr(..)
  ) where

import Data.Map.Strict (Map)
import IL.Cfg (Label)
import IL.Core (Ident)
import Target.PE16.ISA

newtype VReg = VReg Int
  deriving (Eq, Ord, Show)

type SlotId = Int

data Home
  = HomeReg Reg
  | HomeSlot SlotId
  deriving (Eq, Ord, Show)

-- | Abstract instruction over virtual registers.
data AInstr
  = ALabel Label
  | ALi16 VReg Int
  | AMov VReg VReg
  | AAlu AluOp VReg VReg
  | ACmp VReg VReg
  | ABcc Cond Label
  | AJmp Label
  | AHalt
  | ANop
  deriving (Eq, Ord, Show)

data Asm = Asm
  { asmCode      :: [AInstr]
  , asmVarToVReg :: Map Ident VReg
  , asmVRegToVar :: Map VReg Ident
  }
  deriving (Eq, Show)

-- | Instruction over physical registers plus explicit spill-slot operations.
data HInstr
  = HLabel Label
  | HLi16 Reg Int
  | HMov Reg Reg
  | HAlu AluOp Reg Reg
  | HCmp Reg Reg
  | HBcc Cond Label
  | HJmp Label
  | HHalt
  | HNop
  | HSlotLoad Reg SlotId
  | HSlotStore SlotId Reg
  deriving (Eq, Ord, Show)

data AsmHomes = AsmHomes
  { ahCode      :: [HInstr]
  , ahHomes     :: Map VReg Home
  , ahVarToVReg :: Map Ident VReg
  , ahSlotCount :: Int
  }
  deriving (Eq, Show)

-- | Final PE16 instructions with symbolic labels still to be laid out.
data FinalInstr
  = FLabel Label
  | FInstr Instr
  | FBcc Cond Label
  | FJmp Label
  deriving (Eq, Ord, Show)
