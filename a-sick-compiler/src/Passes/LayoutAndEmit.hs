-- | Lay out labels, relax out-of-range branches, encode PE16 words, and build
-- the listing/symbol map.
module Passes.LayoutAndEmit
  ( Image(..)
  , layoutAndEmit
  ) where

import Data.Bits ((.&.))
import Data.Char (toUpper)
import qualified Data.Map.Strict as M
import Data.Word (Word16)
import Numeric (showHex)

import IL.Asm
import IL.Cfg (Label)
import Target.PE16.Encode (encode)
import Target.PE16.ISA

data Image = Image
  { imgWords   :: [Word16]
  , imgListing :: [String]
  , imgSymbols :: M.Map Label Int
  }
  deriving (Eq, Show)

data RItem
  = RLabel Label
  | RInst Instr
  | RShort Cond Label
  | RLong Cond Label
  | RJmpL Label
  deriving (Eq, Show)

layoutAndEmit :: [FinalInstr] -> Either String Image
layoutAndEmit fins = do
  let items0 = map toR fins
  items <- relax items0
  addrs <- addresses items
  (wordsOut, listingOut, syms) <- finish items addrs
  if length wordsOut > instrWords
    then Left ("program uses " ++ show (length wordsOut)
               ++ " instruction words, limit is " ++ show instrWords)
    else pure Image
      { imgWords = wordsOut
      , imgListing = listingOut
      , imgSymbols = syms
      }
  where
    toR fi = case fi of
      FLabel l -> RLabel l
      FInstr i -> RInst i
      FBcc c l -> RShort c l
      FJmp l -> RJmpL l

itemSize :: RItem -> Int
itemSize (RLabel _) = 0
itemSize (RLong _ _) = 2
itemSize _ = 1

addresses :: [RItem] -> Either String (M.Map Label Int)
addresses items = go 0 M.empty items
  where
    go _ m [] = Right m
    go pos m (x:xs) = case x of
      RLabel l -> go pos (M.insert l pos m) xs
      _ -> go (pos + itemSize x) m xs

relax :: [RItem] -> Either String [RItem]
relax items = do
  addrs <- addresses items
  let (items', changed) = relaxOnce addrs items
  if changed then relax items' else pure items'

relaxOnce :: M.Map Label Int -> [RItem] -> ([RItem], Bool)
relaxOnce addrs = go 0 False []
  where
    go _ changed acc [] = (reverse acc, changed)
    go pos changed acc (x:xs) = case x of
      RLabel _ -> go pos changed (x : acc) xs
      RShort c l ->
        case M.lookup l addrs of
          Nothing -> go (pos + 1) changed (x : acc) xs
          Just target ->
            let off = target - (pos + 1)
            in if off < -128 || off > 127
                 then go (pos + 2) True (RLong c l : acc) xs
                 else go (pos + 1) changed (x : acc) xs
      _ -> go (pos + itemSize x) changed (x : acc) xs

invertCond :: Cond -> Cond
invertCond Eq = Ne
invertCond Ne = Eq
invertCond Cs = Cc
invertCond Cc = Cs
invertCond Mi = Pl
invertCond Pl = Mi
invertCond Ge = Lt
invertCond Lt = Ge

finish :: [RItem] -> M.Map Label Int
       -> Either String ([Word16], [String], M.Map Label Int)
finish items addrs = go 0 [] [] addrs items
  where
    go _ ws ls syms [] = Right (reverse ws, reverse ls, syms)
    go pos ws ls syms (x:xs) = case x of
      RLabel l ->
        let ls' = (l ++ ":") : ls
        in go pos ws ls' syms xs
      RInst ins -> do
        w <- encode ins
        let line = fmt pos w (prettyInstr ins)
        go (pos + 1) (w : ws) (line : ls) syms xs
      RShort c l -> do
        target <- lookupL l addrs
        let off = target - (pos + 1)
        w <- encode (IBcc c off)
        go (pos + 1) (w : ws) (fmt pos w ("Bcc " ++ show c ++ ", " ++ l) : ls) syms xs
      RLong c l -> do
        target <- lookupL l addrs
        let inv = invertCond c
        w1 <- encode (IBcc inv 1)
        w2 <- encode (IJmp target)
        let line1 = fmt pos w1 ("Bcc " ++ show inv ++ ", +1")
            line2 = fmt (pos + 1) w2 ("JMP " ++ show target ++ " ; long Bcc " ++ show c ++ " " ++ l)
        go (pos + 2) (w2 : w1 : ws) (line2 : line1 : ls) syms xs
      RJmpL l -> do
        target <- lookupL l addrs
        w <- encode (IJmp target)
        go (pos + 1) (w : ws) (fmt pos w ("JMP " ++ show target ++ " ; " ++ l) : ls) syms xs

    lookupL l m = maybe (Left ("undefined label " ++ show l)) Right (M.lookup l m)

    fmt pos word text =
      hex4 pos ++ ": " ++ hex4 (fromIntegral word) ++ "  " ++ text

hex4 :: Int -> String
hex4 n =
  let s = map toUpper (showHex (n .&. 0xFFFF) "")
  in replicate (max 0 (4 - length s)) '0' ++ s
