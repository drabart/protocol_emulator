-- | PE16 instruction set definitions from docs/instruction_set.md.
module Target.PE16.ISA
  ( Reg(..)
  , allRegs
  , regToInt
  , intToReg
  , AluOp(..)
  , Cond(..)
  , Instr(..)
  , prettyInstr
  , dataBytes
  , instrWords
  , stackTop
  , slotByteAddress
  , allocatableRegs
  , addressScratchReg
  , spillScratchRegs
  ) where


-- | PE16 registers R0..R15.
data Reg
  = R0 | R1 | R2 | R3 | R4 | R5 | R6 | R7
  | R8 | R9 | R10 | R11 | R12 | R13 | R14 | R15
  deriving (Eq, Ord, Show, Enum, Bounded)

allRegs :: [Reg]
allRegs = [minBound .. maxBound]

regToInt :: Reg -> Int
regToInt = fromEnum

intToReg :: Int -> Maybe Reg
intToReg n
  | n >= 0 && n <= 15 = Just (toEnum n)
  | otherwise = Nothing

-- | ALU register operations (opcode 0x0, funct 0..6).
data AluOp = Add | Sub | And | Or | Xor | Mov | Cmp
  deriving (Eq, Ord, Show, Enum, Bounded)

-- | Minimal PE16 branch conditions (cond 0..7).
data Cond = Eq | Ne | Cs | Cc | Mi | Pl | Ge | Lt
  deriving (Eq, Ord, Show, Enum, Bounded)

-- | Actual PE16 machine instructions.
data Instr
  = IAlu AluOp Reg Reg
  | IAddI Reg Int          -- ^ signed 8-bit immediate (-128..127)
  | IOri Reg Int           -- ^ zero-extended 8-bit immediate (0..255)
  | IMovI Reg Int          -- ^ zero-extended 8-bit immediate (0..255)
  | IMovH Reg Int          -- ^ high byte (0..255), low byte cleared
  | ILw Reg Reg Int        -- ^ LW rt, off4(base), off4 in words
  | ILb Reg Reg Int        -- ^ LB rt, off4(base), off4 in bytes
  | ISw Reg Reg Int        -- ^ SW rt, off4(base), off4 in words
  | ISb Reg Reg Int        -- ^ SB rt, off4(base), off4 in bytes
  | IBcc Cond Int          -- ^ signed word offset (-128..127)
  | IJmp Int               -- ^ absolute word address (0..4095)
  | ICall Int              -- ^ absolute word address (0..4095)
  | IJr Reg
  | IRet
  | IHalt
  | INop
  deriving (Eq, Ord, Show)

aluName :: AluOp -> String
aluName Add = "ADD"
aluName Sub = "SUB"
aluName And = "AND"
aluName Or  = "OR"
aluName Xor = "XOR"
aluName Mov = "MOV"
aluName Cmp = "CMP"

condName :: Cond -> String
condName Eq = "EQ"
condName Ne = "NE"
condName Cs = "CS"
condName Cc = "CC"
condName Mi = "MI"
condName Pl = "PL"
condName Ge = "GE"
condName Lt = "LT"

regName :: Reg -> String
regName r = "R" ++ show (regToInt r)

-- | Human-readable mnemonic for listings and tests.
prettyInstr :: Instr -> String
prettyInstr (IAlu op a b)
  | op == Cmp = "CMP " ++ regName a ++ ", " ++ regName b
  | otherwise = aluName op ++ " " ++ regName a ++ ", " ++ regName b
prettyInstr (IAddI r imm) = "ADDI " ++ regName r ++ ", " ++ show imm
prettyInstr (IOri r imm)  = "ORI " ++ regName r ++ ", " ++ show imm
prettyInstr (IMovI r imm) = "MOVI " ++ regName r ++ ", " ++ show imm
prettyInstr (IMovH r imm) = "MOVH " ++ regName r ++ ", " ++ show imm
prettyInstr (ILw rt base off) = "LW " ++ regName rt ++ ", " ++ show off ++ "(" ++ regName base ++ ")"
prettyInstr (ILb rt base off) = "LB " ++ regName rt ++ ", " ++ show off ++ "(" ++ regName base ++ ")"
prettyInstr (ISw rt base off) = "SW " ++ regName rt ++ ", " ++ show off ++ "(" ++ regName base ++ ")"
prettyInstr (ISb rt base off) = "SB " ++ regName rt ++ ", " ++ show off ++ "(" ++ regName base ++ ")"
prettyInstr (IBcc cond off) = "Bcc " ++ condName cond ++ ", " ++ show off
prettyInstr (IJmp addr) = "JMP " ++ show addr
prettyInstr (ICall addr) = "CALL " ++ show addr
prettyInstr (IJr r) = "JR " ++ regName r
prettyInstr IRet = "RET"
prettyInstr IHalt = "HALT"
prettyInstr INop = "NOP"

-- Current RTL capacities and target conventions.
dataBytes :: Int
dataBytes = 1024

instrWords :: Int
instrWords = 1024

-- | Initial stack pointer: top of usable data RAM, word aligned.
stackTop :: Int
stackTop = 0x03FE

-- | Byte address of a spill slot. Slot 0 is at stackTop - 2.
slotByteAddress :: Int -> Int
slotByteAddress slot = stackTop - 2 * (slot + 1)

-- | Registers the allocator may assign to virtual registers.
-- R11 is reserved for address materialization in patching; R12/R13 are
-- spill scratches; R14 is the link register (unused in v0); R15 is SP.
allocatableRegs :: [Reg]
allocatableRegs = [R0, R1, R2, R3, R4, R5, R6, R7, R8, R9, R10]

addressScratchReg :: Reg
addressScratchReg = R11

spillScratchRegs :: (Reg, Reg)
spillScratchRegs = (R12, R13)
