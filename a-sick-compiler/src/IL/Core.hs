-- | Desugared typed core IL.
module IL.Core
  ( Ident
  , Width(..)
  , widthMask
  , w8
  , w16
  , wBool
  , UnOp(..)
  , BinOp(..)
  , Expr(..)
  , Stmt(..)
  , Core(..)
  , exprWidth
  , isCompare
  ) where

type Ident = String

-- | Value width in bits (1..16). Values are represented in 16-bit registers.
newtype Width = Width { widthBits :: Int }
  deriving (Eq, Ord, Show)

w8, w16, wBool :: Width
w8 = Width 8
w16 = Width 16
wBool = Width 1

widthMask :: Width -> Int
widthMask (Width 16) = 0xFFFF
widthMask (Width n)  = (1 `shiftL` n) - 1
  where
    shiftL x 0 = x
    shiftL x k = x * (2 ^ k)

data UnOp = UNeg | UBitNot
  deriving (Eq, Ord, Show)

data BinOp
  = BAdd | BSub
  | BAnd | BOr | BXor
  | BShl | BShr
  | BEq | BNe | BLt | BLe | BGt | BGe
  deriving (Eq, Ord, Show)

data Expr
  = ELit Int
  | EVar Ident Width
  | EUnary UnOp Expr
  | EBin BinOp Expr Expr
  deriving (Eq, Show)

data Stmt
  = SDecl Ident Width (Maybe Expr)
  | SAssign Ident Width Expr
  | SIf Expr [Stmt] [Stmt]
  | SWhile Expr [Stmt]
  | SDoWhile [Stmt] Expr
  | SBlock [Stmt]
  deriving (Eq, Show)

newtype Core = Core { coreEntry :: [Stmt] }
  deriving (Eq, Show)

exprWidth :: Expr -> Width
exprWidth (ELit _) = w16
exprWidth (EVar _ w) = w
exprWidth (EUnary _ _) = w16
exprWidth (EBin _ _ _) = w16

isCompare :: BinOp -> Bool
isCompare op = op `elem` [BEq, BNe, BLt, BLe, BGt, BGe]
