-- | PE16 instruction encoder and decoder.
module Target.PE16.Encode
  ( encode
  , decode
  ) where

import Data.Bits
import Data.Word (Word16)

import Target.PE16.ISA

within :: String -> Int -> Int -> Int -> Either String ()
within what lo hi x
  | x >= lo && x <= hi = Right ()
  | otherwise = Left (what ++ " out of range: " ++ show x
                      ++ " (expected " ++ show lo ++ ".." ++ show hi ++ ")")

word16 :: Int -> Word16
word16 = fromIntegral . (.&. 0xFFFF)

-- | Encode an @Instr@ to its 16-bit PE16 word.
encode :: Instr -> Either String Word16
encode instr = case instr of
  IAlu op ra rb ->
    let funct = fromEnum op
        v = (0 `shiftL` 12) .|. (regToInt ra `shiftL` 8)
            .|. (regToInt rb `shiftL` 4) .|. funct
    in Right (word16 v)

  IAddI ra imm -> do
    within "ADDI immediate" (-128) 127 imm
    Right (word16 ((1 `shiftL` 12) .|. (regToInt ra `shiftL` 8) .|. (imm .&. 0xFF)))

  IOri ra imm -> do
    within "ORI immediate" 0 255 imm
    Right (word16 ((2 `shiftL` 12) .|. (regToInt ra `shiftL` 8) .|. imm))

  IMovI ra imm -> do
    within "MOVI immediate" 0 255 imm
    Right (word16 ((3 `shiftL` 12) .|. (regToInt ra `shiftL` 8) .|. imm))

  IMovH ra imm -> do
    within "MOVH immediate" 0 255 imm
    Right (word16 ((4 `shiftL` 12) .|. (regToInt ra `shiftL` 8) .|. imm))

  ILw rt base off -> memInstr 0x8 rt base off
  ILb rt base off -> memInstr 0x9 rt base off
  ISw rt base off -> memInstr 0xA rt base off
  ISb rt base off -> memInstr 0xB rt base off

  IBcc cond off -> do
    within "Bcc offset" (-128) 127 off
    Right (word16 ((0xC `shiftL` 12) .|. (fromEnum cond `shiftL` 8) .|. (off .&. 0xFF)))

  IJmp addr -> do
    within "JMP address" 0 4095 addr
    Right (word16 ((0xD `shiftL` 12) .|. addr))

  ICall addr -> do
    within "CALL address" 0 4095 addr
    Right (word16 ((0xE `shiftL` 12) .|. addr))

  IJr r  -> Right (word16 ((0xF `shiftL` 12) .|. (0 `shiftL` 8) .|. (regToInt r `shiftL` 4)))
  IRet   -> Right (word16 ((0xF `shiftL` 12) .|. (1 `shiftL` 8)))
  IHalt  -> Right (word16 ((0xF `shiftL` 12) .|. (2 `shiftL` 8)))
  INop   -> Right (word16 ((0xF `shiftL` 12) .|. (3 `shiftL` 8)))

memInstr :: Int -> Reg -> Reg -> Int -> Either String Word16
memInstr op rt base off = do
  within "memory off4" (-8) 7 off
  Right (word16 ((op `shiftL` 12) .|. (regToInt rt `shiftL` 8)
                 .|. (regToInt base `shiftL` 4) .|. (off .&. 0xF)))

-- | Decode a 16-bit PE16 word. Free/illegal fields return Left.
decode :: Word16 -> Either String Instr
decode w =
  let op = fromIntegral ((w `shiftR` 12) .&. 0xF) :: Int
      ra = (w `shiftR` 8) .&. 0xF
      rb = (w `shiftR` 4) .&. 0xF
      lo = w .&. 0xF
      imm8 = fromIntegral (w .&. 0xFF) :: Int
      simm8 = if imm8 >= 128 then imm8 - 256 else imm8
      simm4 = let x = fromIntegral lo :: Int in if x >= 8 then x - 16 else x
      regAt n = maybe (Left ("invalid register field " ++ show n)) Right (intToReg n)
  in case op of
       0x0 -> do
         raR <- regAt (fromIntegral ra)
         rbR <- regAt (fromIntegral rb)
         let funct = fromIntegral lo :: Int
         if funct <= 6
           then Right (IAlu (toEnum funct) raR rbR)
           else Left ("illegal ALU funct " ++ show funct)
       0x1 -> do
         raR <- regAt (fromIntegral ra)
         Right (IAddI raR simm8)
       0x2 -> do
         raR <- regAt (fromIntegral ra)
         Right (IOri raR imm8)
       0x3 -> do
         raR <- regAt (fromIntegral ra)
         Right (IMovI raR imm8)
       0x4 -> do
         raR <- regAt (fromIntegral ra)
         Right (IMovH raR imm8)
       0x8 -> memDecode ILw ra rb simm4
       0x9 -> memDecode ILb ra rb simm4
       0xA -> memDecode ISw ra rb simm4
       0xB -> memDecode ISb ra rb simm4
       0xC -> do
         let cond = fromIntegral ra :: Int
         condR <- if cond <= 7
                    then Right (toEnum cond)
                    else Left ("illegal branch condition " ++ show cond)
         Right (IBcc condR simm8)
       0xD -> Right (IJmp (fromIntegral (w .&. 0xFFF)))
       0xE -> Right (ICall (fromIntegral (w .&. 0xFFF)))
       0xF -> do
         let subop = fromIntegral ra :: Int
             arg = fromIntegral rb :: Int
         case subop of
           0 -> do
             r <- regAt arg
             Right (IJr r)
           1 -> Right IRet
           2 -> Right IHalt
           3 -> Right INop
           _ -> Left ("illegal control subop " ++ show subop)
       _ -> Left ("illegal opcode " ++ show op)
  where
    memDecode con ra rb off = do
      rt <- maybe (Left "invalid rt register") Right (intToReg (fromIntegral ra))
      base <- maybe (Left "invalid base register") Right (intToReg (fromIntegral rb))
      Right (con rt base off)
