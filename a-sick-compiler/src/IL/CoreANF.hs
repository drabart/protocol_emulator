-- | A-normal form core IL (complex operands removed).
module IL.CoreANF
  ( Atom(..)
  , AStmt(..)
  , AOp(..)
  , ARel(..)
  ) where

import IL.Core

data Atom
  = ALit Int
  | AVar Ident
  deriving (Eq, Ord, Show)

data ARel = REq | RNe | RLt | RLe | RGt | RGe
  deriving (Eq, Ord, Show)

data AOp
  = AUn UnOp
  | ABin BinOp
  deriving (Eq, Ord, Show)

data AStmt
  = AAssign Ident Width Atom
  | AUnary Ident Width UnOp Atom
  | ABinary Ident Width BinOp Atom Atom
  | ACompare Ident ARel Atom Atom
  | AIf Atom [AStmt] [AStmt]
  | AWhile [AStmt] Atom [AStmt]    -- condition setup statements, condition atom, body
  | ADoWhile [AStmt] [AStmt] Atom  -- body, condition setup statements, condition atom
  deriving (Eq, Show)
