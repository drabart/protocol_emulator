-- | Control-flow graph IL after explicate-control.
module IL.Cfg
  ( Label
  , SimpleStmt(..)
  , Term(..)
  , Block(..)
  , Cfg(..)
  ) where

import Data.Map.Strict (Map)
import IL.Core (BinOp, Ident, UnOp, Width)
import IL.CoreANF (ARel, Atom (..))

type Label = String

data SimpleStmt
  = SSet Ident Width Atom
  | SUnary Ident Width UnOp Atom
  | SBin Ident Width BinOp Atom Atom
  deriving (Eq, Show)

data Term
  = TGoto Label
  | TIf Atom Label Label
  | TIfRel ARel Atom Atom Label Label
  | THalt
  deriving (Eq, Show)

data Block = Block
  { blockStmts :: [SimpleStmt]
  , blockTerm  :: Term
  }
  deriving (Eq, Show)

data Cfg = Cfg
  { cfgEntry  :: Label
  , cfgBlocks :: Map Label Block
  }
  deriving (Eq, Show)
