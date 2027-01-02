-- | Select PE16 instruction sequences from the CFG (abstract virtual regs).
module Passes.SelectInstructions
  ( selectInstructions
  ) where

import qualified Data.Map.Strict as M

import IL.Asm
import IL.Cfg
import IL.Core (BinOp (..), Ident, UnOp (..), Width, widthBits, widthMask)
import IL.CoreANF (ARel (..), Atom (..))
import Target.PE16.ISA (AluOp (..), Cond (..))

data SelState = SelState
  { ssCode :: [AInstr]         -- reversed
  , ssNext :: Int
  , ssVarToV :: M.Map Ident VReg
  , ssVToVar :: M.Map VReg Ident
  }

newtype Gen a = Gen { unGen :: SelState -> Either String (a, SelState) }

instance Functor Gen where
  fmap f (Gen g) = Gen $ \s -> do
    (a, s') <- g s
    pure (f a, s')

instance Applicative Gen where
  pure a = Gen $ \s -> Right (a, s)
  Gen gf <*> Gen ga = Gen $ \s -> do
    (f, s1) <- gf s
    (a, s2) <- ga s1
    pure (f a, s2)

instance Monad Gen where
  Gen ga >>= f = Gen $ \s -> do
    (a, s1) <- ga s
    unGen (f a) s1

genFail :: String -> Gen a
genFail msg = Gen $ \_ -> Left msg

getS :: Gen SelState
getS = Gen $ \s -> Right (s, s)

putS :: SelState -> Gen ()
putS s = Gen $ \_ -> Right ((), s)

emit :: AInstr -> Gen ()
emit i = do
  s <- getS
  putS s { ssCode = i : ssCode s }

freshTempVReg :: Gen VReg
freshTempVReg = do
  s <- getS
  let n = ssNext s
  putS s { ssNext = n + 1 }
  pure (VReg n)

vregOf :: Ident -> Gen VReg
vregOf name = do
  s <- getS
  case M.lookup name (ssVarToV s) of
    Just v -> pure v
    Nothing -> do
      let v = VReg (ssNext s)
      putS s { ssNext = ssNext s + 1
             , ssVarToV = M.insert name v (ssVarToV s)
             , ssVToVar = M.insert v name (ssVToVar s)
             }
      pure v

atomToVReg :: Atom -> Gen VReg
atomToVReg (AVar n) = vregOf n
atomToVReg (ALit n) = do
  v <- freshTempVReg
  emit (ALi16 v (n `mod` 65536))
  pure v

loadInto :: VReg -> Atom -> Gen ()
loadInto dst (ALit n) = emit (ALi16 dst (n `mod` 65536))
loadInto dst (AVar n) = do
  src <- vregOf n
  if src == dst then pure () else emit (AMov dst src)

maskReg :: VReg -> Width -> Gen ()
maskReg dst w
  | widthBits w >= 16 = pure ()
  | otherwise = do
      m <- freshTempVReg
      emit (ALi16 m (widthMask w))
      emit (AAlu And dst m)

selectInstructions :: Cfg -> Either String Asm
selectInstructions cfg = do
  let entry = cfgEntry cfg
      blocks = cfgBlocks cfg
      order = entry : [l | l <- M.keys blocks, l /= entry]
  (_, finalSt) <- unGen (mapM_ (selBlock blocks) order)
    (SelState [] 0 M.empty M.empty)
  pure Asm
    { asmCode = reverse (ssCode finalSt)
    , asmVarToVReg = ssVarToV finalSt
    , asmVRegToVar = ssVToVar finalSt
    }

selBlock :: M.Map Label Block -> Label -> Gen ()
selBlock blocks lbl =
  case M.lookup lbl blocks of
    Nothing -> genFail ("missing CFG block " ++ lbl)
    Just (Block stmts term) -> do
      emit (ALabel lbl)
      mapM_ selSimple stmts
      selTerm term

selSimple :: SimpleStmt -> Gen ()
selSimple st = case st of
  SSet dst w atom -> do
    d <- vregOf dst
    loadInto d atom
    maskReg d w

  SUnary dst w op atom -> do
    d <- vregOf dst
    src <- freshTempVReg
    loadInto src atom
    case op of
      UNeg -> do
        emit (ALi16 d 0)
        emit (AAlu Sub d src)
      UBitNot -> do
        emit (AMov d src)
        t <- freshTempVReg
        emit (ALi16 t 0xFFFF)
        emit (AAlu Xor d t)
    maskReg d w

  SBin dst w op a b -> case op of
    BShl -> genFail "shift operations are not implemented until M2"
    BShr -> genFail "shift operations are not implemented until M2"
    BAdd -> bin Add
    BSub -> bin Sub
    BAnd -> bin And
    BOr  -> bin Or
    BXor -> bin Xor
    _ -> genFail ("comparison operation reached instruction selection: " ++ show op)
    where
      bin alu = do
        d <- vregOf dst
        va <- freshTempVReg
        vb <- freshTempVReg
        loadInto va a
        loadInto vb b
        emit (AMov d va)
        emit (AAlu alu d vb)
        maskReg d w

selTerm :: Term -> Gen ()
selTerm term = case term of
  TGoto l -> emit (AJmp l)
  THalt -> emit AHalt
  TIf atom lT lF -> do
    a <- atomToVReg atom
    z <- freshTempVReg
    emit (ALi16 z 0)
    emit (ACmp a z)
    emit (ABcc Ne lT)
    emit (AJmp lF)
  TIfRel rel a b lT lF -> do
    va <- atomToVReg a
    vb <- atomToVReg b
    let branch x y cond = do
          emit (ACmp x y)
          emit (ABcc cond lT)
          emit (AJmp lF)
    case rel of
      REq -> branch va vb Eq
      RNe -> branch va vb Ne
      RLt -> branch va vb Cc
      RLe -> branch vb va Cs
      RGt -> branch vb va Cc
      RGe -> branch va vb Cs
