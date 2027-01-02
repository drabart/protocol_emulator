-- | Reference PE16 instruction-set simulator for compiler tests.
module PE16Sim
  ( Flags(..)
  , PE16State(..)
  , initialState
  , runProgram
  , getReg
  , readMemWord
  , readMemByte
  ) where

import Data.Bits hiding (And, Xor)
import qualified Data.Map.Strict as M
import Data.Word (Word8, Word16)

import Target.PE16.Encode (decode)
import Target.PE16.ISA

data Flags = Flags
  { fZ, fN, fC, fV :: Bool
  }
  deriving (Eq, Show)

data PE16State = PE16State
  { psPc     :: Int
  , psRegs   :: M.Map Int Word16
  , psFlags  :: Flags
  , psMem    :: M.Map Int Word8
  , psHalted :: Bool
  , psCycles :: Int
  }
  deriving (Eq, Show)

initialState :: PE16State
initialState = PE16State
  { psPc = 0
  , psRegs = M.fromList [(i, 0) | i <- [0 .. 15]]
  , psFlags = Flags False False False False
  , psMem = M.empty
  , psHalted = False
  , psCycles = 0
  }

getReg :: Reg -> PE16State -> Word16
getReg r st = M.findWithDefault 0 (regToInt r) (psRegs st)

setReg :: Reg -> Word16 -> PE16State -> PE16State
setReg r v st = st { psRegs = M.insert (regToInt r) v (psRegs st) }

readMemByte :: Int -> PE16State -> Word8
readMemByte addr st = M.findWithDefault 0 (addr .&. 0xFFFF) (psMem st)

readMemWord :: Int -> PE16State -> Word16
readMemWord addr st =
  let a = (addr .&. 0xFFFF) .&. 0xFFFE
      lo = fromIntegral (readMemByte a st) :: Word16
      hi = fromIntegral (readMemByte (a + 1) st) :: Word16
  in lo .|. (hi `shiftL` 8)

writeByte :: Int -> Word8 -> PE16State -> PE16State
writeByte addr v st =
  st { psMem = M.insert (addr .&. 0xFFFF) v (psMem st) }

writeWord :: Int -> Word16 -> PE16State -> PE16State
writeWord addr v st =
  let a = (addr .&. 0xFFFF) .&. 0xFFFE
      lo = fromIntegral (v .&. 0xFF) :: Word8
      hi = fromIntegral ((v `shiftR` 8) .&. 0xFF) :: Word8
  in writeByte (a + 1) hi (writeByte a lo st)

signed16 :: Word16 -> Int
signed16 w = let n = fromIntegral w :: Int in if n >= 32768 then n - 65536 else n

flagsAdd :: Word16 -> Word16 -> (Word16, Flags)
flagsAdd a b =
  let s = fromIntegral a + fromIntegral b :: Int
      res = fromIntegral (s .&. 0xFFFF) :: Word16
      sr = signed16 res
      v = sr < (-32768) || sr > 32767
  in (res, Flags (res == 0) (testBit res 15) (s > 0xFFFF) v)

flagsSub :: Word16 -> Word16 -> (Word16, Flags)
flagsSub a b =
  let diff = fromIntegral a - fromIntegral b :: Int
      res = fromIntegral (diff .&. 0xFFFF) :: Word16
      v = (testBit a 15 /= testBit b 15) && (testBit res 15 /= testBit a 15)
  in (res, Flags (res == 0) (testBit res 15) (a >= b) v)

flagsLogic :: Word16 -> Flags
flagsLogic res = Flags (res == 0) (testBit res 15) False False

runProgram :: Int -> [Word16] -> Either String PE16State
runProgram maxSteps wordsIn = loop maxSteps initialState
  where
    loop 0 _ = Left "simulator step limit exceeded"
    loop n st
      | psHalted st = Right st
      | otherwise = do
          st' <- step wordsIn st
          if psHalted st'
            then Right st'
            else loop (n - 1) st'

step :: [Word16] -> PE16State -> Either String PE16State
step wordsIn st = do
  let pc = psPc st
  if pc < 0 || pc >= length wordsIn
    then Left ("PC out of program range: " ++ show pc)
    else do
      ins <- decode (wordsIn !! pc)
      pure (exec ins st)

condHolds :: Cond -> Flags -> Bool
condHolds c f = case c of
  Eq -> fZ f
  Ne -> not (fZ f)
  Cs -> fC f
  Cc -> not (fC f)
  Mi -> fN f
  Pl -> not (fN f)
  Ge -> fN f == fV f
  Lt -> fN f /= fV f

exec :: Instr -> PE16State -> PE16State
exec ins st = case ins of
  IAlu op ra rb ->
    let a = getReg ra st
        b = getReg rb st
    in case op of
      Add -> let (r, f) = flagsAdd a b in (setReg ra r st) { psFlags = f, psPc = psPc st + 1 }
      Sub -> let (r, f) = flagsSub a b in (setReg ra r st) { psFlags = f, psPc = psPc st + 1 }
      And -> let r = a .&. b in (setReg ra r st) { psFlags = flagsLogic r, psPc = psPc st + 1 }
      Or  -> let r = a .|. b in (setReg ra r st) { psFlags = flagsLogic r, psPc = psPc st + 1 }
      Xor -> let r = a `xor` b in (setReg ra r st) { psFlags = flagsLogic r, psPc = psPc st + 1 }
      Mov -> (setReg ra b st) { psPc = psPc st + 1 }
      Cmp -> let (_, f) = flagsSub a b in st { psFlags = f, psPc = psPc st + 1 }

  IAddI ra imm ->
    let a = getReg ra st
        b = fromIntegral (imm .&. 0xFFFF) :: Word16
        (r, f) = flagsAdd a b
    in (setReg ra r st) { psFlags = f, psPc = psPc st + 1 }

  IOri ra imm ->
    let a = getReg ra st
        b = fromIntegral (imm .&. 0xFF) :: Word16
        r = a .|. b
    in (setReg ra r st) { psFlags = flagsLogic r, psPc = psPc st + 1 }

  IMovI ra imm -> (setReg ra (fromIntegral (imm .&. 0xFF)) st) { psPc = psPc st + 1 }
  IMovH ra imm ->
    (setReg ra (fromIntegral ((imm .&. 0xFF) `shiftL` 8)) st) { psPc = psPc st + 1 }

  ILw rt base off ->
    let ea = (fromIntegral (getReg base st) + (sext4 off `shiftL` 1)) .&. 0xFFFF
        v = readMemWord ea st
    in (setReg rt v st) { psPc = psPc st + 1, psCycles = psCycles st + 1 }
  ILb rt base off ->
    let ea = (fromIntegral (getReg base st) + sext4 off) .&. 0xFFFF
        v = fromIntegral (readMemByte ea st) :: Word16
    in (setReg rt v st) { psPc = psPc st + 1, psCycles = psCycles st + 1 }
  ISw rt base off ->
    let ea = (fromIntegral (getReg base st) + (sext4 off `shiftL` 1)) .&. 0xFFFF
    in (writeWord ea (getReg rt st) st) { psPc = psPc st + 1 }
  ISb rt base off ->
    let ea = (fromIntegral (getReg base st) + sext4 off) .&. 0xFFFF
    in (writeByte ea (fromIntegral (getReg rt st)) st) { psPc = psPc st + 1 }

  IBcc c off ->
    let next = if condHolds c (psFlags st)
                 then psPc st + 1 + off
                 else psPc st + 1
    in st { psPc = next }
  IJmp addr -> st { psPc = addr }
  ICall addr -> (setReg R14 (fromIntegral (psPc st + 1)) st) { psPc = addr }
  IJr r -> st { psPc = fromIntegral (getReg r st) }
  IRet -> st { psPc = fromIntegral (getReg R14 st) }
  IHalt -> st { psHalted = True }
  INop -> st { psPc = psPc st + 1 }

sext4 :: Int -> Int
sext4 n = if n >= 8 then n - 16 else n
