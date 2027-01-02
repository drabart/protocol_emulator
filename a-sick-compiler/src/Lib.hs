-- | Public compiler pipeline API.
module Lib
  ( CompileOutput(..)
  , CompileReport(..)
  , VariableHome(..)
  , compileSource
  , compileFile
  , renderHex
  , renderListing
  , outputBase
  ) where

import Control.Exception (IOException, try)
import Data.Char (toUpper)
import qualified Data.Map.Strict as M
import Data.Text (Text)
import qualified Data.Text as T
import qualified Data.Text.IO as TIO
import Data.Word (Word16)
import Numeric (showHex)

import IL.Asm
import Language.Parser (parseSurface)
import Passes.AssignHomes (assignHomes)
import Passes.Desugar (desugar)
import Passes.ExplicateControl (explicateControl)
import Passes.LayoutAndEmit (Image (..), layoutAndEmit)
import Passes.PatchInstructions (patchInstructions)
import Passes.PreludeAndConclusion (preludeAndConclusion)
import Passes.RemoveComplex (removeComplex)
import Passes.SelectInstructions (selectInstructions)
import Passes.Uniquify (uniquify)
import Target.PE16.ISA

data VariableHome
  = InReg Reg
  | InSlot Int
  deriving (Eq, Ord, Show)

data CompileReport = CompileReport
  { crVarHomes  :: M.Map String VariableHome
  , crSlotCount :: Int
  , crDataBytes :: Int
  , crWords     :: Int
  , crSymbols   :: M.Map String Int
  }
  deriving (Eq, Show)

data CompileOutput = CompileOutput
  { coImage  :: Image
  , coReport :: CompileReport
  }
  deriving (Eq, Show)

withPass :: String -> Either String a -> Either String a
withPass name = either (Left . ((name ++ ": ") ++)) Right

compileSource :: String -> Either String CompileOutput
compileSource src = do
  surface <- withPass "parse" $
    parseSurface "<input>" (T.pack src)
  core <- withPass "desugar" (desugar surface)
  let coreU = uniquify core
  anf <- withPass "remove-complex" (Right (removeComplex coreU))
  let cfg = explicateControl anf
  asm <- withPass "select-instructions" (selectInstructions cfg)
  homes <- withPass "assign-homes" (assignHomes asm)
  let slots = ahSlotCount homes
      dataUsed = 2 * slots
  if 2 * slots > stackTop
    then Left ("assign-homes: stack frame uses " ++ show dataUsed
               ++ " bytes, limit is " ++ show stackTop)
    else do
      patched <- withPass "patch-instructions" (patchInstructions homes)
      let final = preludeAndConclusion slots patched
      image <- withPass "layout-and-emit" (layoutAndEmit final)
      let homesByVar = M.fromList
            [ (name, toVarHome h)
            | (v, name) <- M.toList (asmVRegToVar asm)
            , Just h <- [M.lookup v (ahHomes homes)]
            ]
          rep = CompileReport
            { crVarHomes = homesByVar
            , crSlotCount = slots
            , crDataBytes = dataUsed
            , crWords = length (imgWords image)
            , crSymbols = imgSymbols image
            }
      pure (CompileOutput image rep)
  where
    toVarHome (HomeReg r) = InReg r
    toVarHome (HomeSlot s) = InSlot s

compileFile :: FilePath -> IO (Either String CompileOutput)
compileFile path = do
  res <- try (TIO.readFile path) :: IO (Either IOException Text)
  case res of
    Left err -> pure (Left ("cannot read " ++ path ++ ": " ++ show err))
    Right txt -> pure (compileSource (T.unpack txt))

hex4Word :: Word16 -> String
hex4Word w =
  let s = map toUpper (showHex (fromIntegral w :: Integer) "")
  in replicate (max 0 (4 - length s)) '0' ++ s

renderHex :: Image -> String
renderHex img = unlines (map hex4Word (imgWords img))

renderListing :: CompileOutput -> String
renderListing out =
  let rep = coReport out
      homes = M.toList (crVarHomes rep)
      formatHome (n, h) = "; var " ++ n ++ " -> " ++ show h
      syms = M.toList (crSymbols rep)
      formatSym (l, a) = "; label " ++ l ++ " @ " ++ show a
  in unlines $
       [ "; a-sick-compiler PE16 listing"
       , "; words: " ++ show (crWords rep)
       , "; data-bytes: " ++ show (crDataBytes rep)
       , "; spill-slots: " ++ show (crSlotCount rep)
       ]
       ++ map formatHome homes
       ++ map formatSym syms
       ++ imgListing (coImage out)

outputBase :: FilePath -> FilePath
outputBase path =
  let (dir, name) = splitDir path
      stem = case break (== '.') name of
               (a, _) -> if null a then name else a
  in if null dir then stem else dir ++ "/" ++ stem
  where
    splitDir p = case break (== '/') (reverse p) of
      (revName, []) -> ("", reverse revName)
      (revName, _ : rest) -> (reverse rest, reverse revName)
