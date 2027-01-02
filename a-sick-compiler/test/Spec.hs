module Main (main) where

import Control.Monad (forM_)
import qualified Data.Map.Strict as M
import Data.Word (Word16)
import System.Exit (exitFailure, exitSuccess)

import Lib
import IL.Asm (FinalInstr(..))
import Passes.LayoutAndEmit (Image(..), layoutAndEmit)
import PE16Sim
import Target.PE16.Encode (decode, encode)
import Target.PE16.ISA

type Test = (String, Either String ())

assertEq :: (Eq a, Show a) => String -> a -> a -> Either String ()
assertEq label expected actual
  | expected == actual = Right ()
  | otherwise = Left (label ++ ": expected " ++ show expected
                      ++ ", got " ++ show actual)

assertTrue :: String -> Bool -> Either String ()
assertTrue label ok = if ok then Right () else Left label

assertLeftContains :: String -> String -> Either String a -> Either String ()
assertLeftContains label sub r = case r of
  Left msg | sub `isInfixOf` msg -> Right ()
  Left msg -> Left (label ++ ": error " ++ show msg ++ " did not contain " ++ show sub)
  Right _ -> Left (label ++ ": expected failure containing " ++ show sub)

isInfixOf :: String -> String -> Bool
isInfixOf needle hay = any (isPrefixOf needle) (tails hay)
  where
    isPrefixOf [] _ = True
    isPrefixOf _ [] = False
    isPrefixOf (a:as) (b:bs) = a == b && isPrefixOf as bs
    tails [] = [[]]
    tails xs@(_:xs') = xs : tails xs'

runCompiled :: String -> Int -> Either String (CompileOutput, PE16State)
runCompiled src steps = do
  out <- compileSource src
  sim <- runProgram steps (imgWords (coImage out))
  pure (out, sim)

varValue :: CompileOutput -> PE16State -> String -> Either String Word16
varValue out sim name =
  case M.lookup name (crVarHomes (coReport out)) of
    Nothing -> Left ("no home recorded for variable " ++ name
                     ++ "; homes: " ++ show (M.keys (crVarHomes (coReport out))))
    Just (InReg r) -> Right (getReg r sim)
    Just (InSlot s) -> Right (readMemWord (slotByteAddress s) sim)

checkVar :: String -> String -> Int -> String -> Word16 -> Either String ()
checkVar label src steps name expected = do
  (out, sim) <- runCompiled src steps
  actual <- varValue out sim name
  assertEq label expected actual

main :: IO ()
main = do
  let results = map run tests
  forM_ results $ \(name, res) -> case res of
    Right () -> putStrLn ("PASS " ++ name)
    Left err -> putStrLn ("FAIL " ++ name ++ ": " ++ err)
  let failed = [name | (name, Left _) <- results]
  if null failed
    then do
      putStrLn ("all " ++ show (length results) ++ " tests passed")
      exitSuccess
    else do
      putStrLn (show (length failed) ++ " test(s) failed")
      exitFailure
  where
    run (name, res) = (name, res)

tests :: [Test]
tests =
  encoderTests ++ simulatorTests ++ compilerTests ++ errorTests

encoderTests :: [Test]
encoderTests =
  [ ("encode ALU ADD", enc (IAlu Add R1 R2) 0x0120)
  , ("encode ALU SUB", enc (IAlu Sub R3 R4) 0x0341)
  , ("encode ALU AND", enc (IAlu And R5 R6) 0x0562)
  , ("encode ALU OR", enc (IAlu Or R7 R8) 0x0783)
  , ("encode ALU XOR", enc (IAlu Xor R9 R10) 0x09A4)
  , ("encode ALU MOV", enc (IAlu Mov R11 R12) 0x0BC5)
  , ("encode ALU CMP", enc (IAlu Cmp R13 R14) 0x0DE6)
  , ("encode ADDI -1", enc (IAddI R1 (-1)) 0x11FF)
  , ("encode ORI", enc (IOri R2 0x34) 0x2234)
  , ("encode MOVI", enc (IMovI R3 0x12) 0x3312)
  , ("encode MOVH", enc (IMovH R4 0x12) 0x4412)
  , ("encode LW", enc (ILw R1 R2 (-1)) 0x812F)
  , ("encode LB", enc (ILb R1 R2 7) 0x9127)
  , ("encode SW", enc (ISw R3 R4 (-8)) 0xA348)
  , ("encode SB", enc (ISb R5 R6 (-1)) 0xB56F)
  , ("encode Bcc EQ 0", enc (IBcc Eq 0) 0xC000)
  , ("encode Bcc NE -1", enc (IBcc Ne (-1)) 0xC1FF)
  , ("encode Bcc CS 127", enc (IBcc Cs 127) 0xC27F)
  , ("encode Bcc LT -128", enc (IBcc Lt (-128)) 0xC780)
  , ("encode JMP", enc (IJmp 0x123) 0xD123)
  , ("encode CALL", enc (ICall 0x456) 0xE456)
  , ("encode JR", enc (IJr R7) 0xF070)
  , ("encode RET", enc IRet 0xF100)
  , ("encode HALT", enc IHalt 0xF200)
  , ("encode NOP", enc INop 0xF300)
  , ("roundtrip all instrs", mapM_ roundtrip allInstrs)
  , ("invalid ADDI range", assertIsLeft (encode (IAddI R1 128)))
  , ("invalid Bcc range", assertIsLeft (encode (IBcc Eq 128)))
  , ("invalid off4 range", assertIsLeft (encode (ILw R1 R2 8)))
  , ("invalid JMP range", assertIsLeft (encode (IJmp 4096)))
  , ("decode illegal opcode", assertIsLeft (decode 0x5000))
  , ("decode illegal alu funct", assertIsLeft (decode 0x0007))
  ]
  where
    enc ins expected = do
      w <- encode ins
      assertEq "encoded word" (expected :: Word16) w
    roundtrip ins = do
      w <- encode ins
      d <- decode w
      assertEq "decode roundtrip" ins d
    assertIsLeft :: Either String a -> Either String ()
    assertIsLeft (Left _) = Right ()
    assertIsLeft (Right _) = Left "expected encoding/decoding error"

allInstrs :: [Instr]
allInstrs =
  [ IAlu op a b | op <- [minBound .. maxBound], a <- [R0, R1, R15], b <- [R0, R7, R14] ]
  ++ [ IAddI R1 (-128), IAddI R7 0, IAddI R15 127 ]
  ++ [ IOri R2 0, IOri R3 255 ]
  ++ [ IMovI R4 0, IMovI R5 255 ]
  ++ [ IMovH R6 0, IMovH R7 255 ]
  ++ [ ILw R1 R2 (-8), ILw R3 R4 7
     , ILb R5 R6 (-8), ILb R7 R8 7
     , ISw R9 R10 (-8), ISw R11 R12 7
     , ISb R13 R14 (-8), ISb R15 R0 7 ]
  ++ [ IBcc c off | c <- [minBound .. maxBound], off <- [-128, 0, 127] ]
  ++ [ IJmp 0, IJmp 4095, ICall 0, ICall 4095, IJr R0, IJr R15
     , IRet, IHalt, INop ]

simulatorTests :: [Test]
simulatorTests =
  [ ("sim arithmetic and flags", simProgram
      [ IAddI R1 5
      , IAddI R2 7
      , IAlu Add R1 R2
      , ICall 5
      , IHalt
      , IAddI R1 1
      , IRet
      ]
      $ \st -> assertEq "R1 sum" (13 :: Word16) (getReg R1 st))
  , ("sim branch and memory", simProgram
      [ IMovI R1 3
      , IMovI R2 0
      , IAddI R2 1
      , IAddI R1 (-1)
      , IBcc Ne (-3)
      , ISw R2 R0 0
      , ILw R3 R0 0
      , IHalt
      ]
      $ \st -> do
          assertEq "R2 count" (3 :: Word16) (getReg R2 st)
          assertEq "loaded word" (3 :: Word16) (getReg R3 st))
  ]
  where
    simProgram ins f = do
      ws <- mapM encode ins
      st <- runProgram 1000 ws
      _ <- f st
      assertEq "halted" True (psHalted st)

compilerTests :: [Test]
compilerTests =
  [ ("compile arithmetic, if, while", checkVar "out" progIf 100000 "out" 301)
  , ("compile while sum", checkVar "out" progSum 100000 "out" 55)
  , ("compile u8/u16 mask wrap", checkVar "out" progWrap 10000 "out" 8)
  , ("compile macro hygiene/global", checkVar "out" progMacro 10000 "out" 10)
  , ("compile do-while", checkVar "out" progDoWhile 10000 "out" 5)
  , ("compile nested control", checkVar "out" progNested 100000 "out" 45)
  , ("compile spill path", spillTest)
  , ("layout long branch relaxation", layoutRelaxTest)
  ]
  where
    progIf = unlines
      [ "const u8 K = 7;"
      , "u8 a = 5;"
      , "u16 b = 300;"
      , "u16 out = 0;"
      , "@entry program main {"
      , "  u8 c;"
      , "  c = a + K;"
      , "  if (c == 12) { b = b + 1; } else { b = 0; }"
      , "  while (c > 0) { c = c - 1; }"
      , "  out = b + c;"
      , "}"
      ]
    progSum = unlines
      [ "u16 sum = 0;"
      , "u8 i = 0;"
      , "u16 out = 0;"
      , "@entry program main {"
      , "  while (i < 10) {"
      , "    sum = sum + i;"
      , "    i = i + 1;"
      , "  }"
      , "  out = sum + i;"
      , "}"
      ]
    progWrap = unlines
      [ "u8 x = 250;"
      , "u16 y = 65530;"
      , "u16 out = 0;"
      , "@entry program main {"
      , "  x = x + 10;"
      , "  y = y + 10;"
      , "  out = x + y;"
      , "}"
      ]
    progMacro = unlines
      [ "u8 g = 1;"
      , "u8 out = 0;"
      , "inline macro addv(u8 v) { u8 t; t = v + 1; g = g + t; }"
      , "@entry program main { addv(2); addv(5); out = g; }"
      ]
    progDoWhile = unlines
      [ "u8 n = 0;"
      , "u8 out = 0;"
      , "@entry program main {"
      , "  do { n = n + 1; } while (n < 5);"
      , "  out = n;"
      , "}"
      ]
    progNested = unlines
      [ "u16 r = 0;"
      , "u8 i = 0;"
      , "u8 j = 0;"
      , "u16 out = 0;"
      , "@entry program main {"
      , "  while (i < 10) {"
      , "    j = 0;"
      , "    while (j < i) { r = r + 1; j = j + 1; }"
      , "    i = i + 1;"
      , "  }"
      , "  out = r;"
      , "}"
      ]
    spillTest = do
      let n = 20 :: Int
      let src = unlines $
            [ "u16 result = 0;" ]
            ++ [ "u8 a" ++ show i ++ " = " ++ show (i + 1) ++ ";" | i <- [0 .. n - 1] ]
            ++ [ "@entry program main {"
               , "  result = " ++ joinPlus ["a" ++ show i | i <- [0 .. n - 1]] ++ ";"
               , "}"
               ]
      (out, sim) <- runCompiled src 200000
      v <- varValue out sim "result"
      assertEq "spill result" (210 :: Word16) v
      assertTrue "spill slots expected > 7" (crSlotCount (coReport out) > 7)
    layoutRelaxTest = do
      let filler = replicate 130 (FInstr INop)
          fins = [FBcc Eq "far", FInstr IHalt] ++ filler
                 ++ [FLabel "far", FInstr IHalt]
      img <- layoutAndEmit fins
      assertEq "long branch word count" 134 (length (imgWords img))
      case mapM decode (take 2 (imgWords img)) of
        Right [IBcc Ne 1, IJmp 133] -> Right ()
        other -> Left ("relaxed branch sequence: " ++ show other)
    joinPlus [] = ""
    joinPlus [x] = x
    joinPlus (x:xs) = x ++ " + " ++ joinPlus xs

errorTests :: [Test]
errorTests =
  [ ("recursive macro rejected",
      assertLeftContains "recursive macro" "recursive macro"
        (compileSource (unlines
          [ "inline macro f(u8 x) { f(x); }"
          , "@entry program main { f(1); }"
          ])))
  , ("undefined variable rejected",
      assertLeftContains "undefined" "undefined"
        (compileSource (unlines
          [ "@entry program main { x = 1; }"
          ])))
  , ("parse error has location",
      assertLeftContains "parse error" "1:"
        (compileSource "u8 x = ;"))
  , ("multiple programs rejected",
      assertLeftContains "multiple" "multiple"
        (compileSource (unlines
          [ "@entry program a { }"
          , "@entry program b { }"
          ])))
  ]
