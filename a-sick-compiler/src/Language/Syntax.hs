-- | Surface syntax for the a-sick-compiler source language.
module Language.Syntax
  ( Surface(..)
  , TopItem(..)
  , Stmt(..)
  , Expr(..)
  , Type(..)
  , MacroParam(..)
  , UnaryOp(..)
  , BinaryOp(..)
  ) where

type Name = String

data Surface = Surface [TopItem]
  deriving (Eq, Show)

data Type = TU8 | TU16 | TBool
  deriving (Eq, Ord, Show)

data MacroParam = MacroParam Name Type
  deriving (Eq, Show)

data TopItem
  = TConst (Maybe Type) Name Expr
  | TVarDecl Name Type (Maybe Expr)
  | TMacro Name [MacroParam] [Stmt]
  | TProgram Name [Stmt]
  deriving (Eq, Show)

data Stmt
  = SBlock [Stmt]
  | SVarDecl Name Type (Maybe Expr)
  | SAssign Name Expr
  | SIf Expr Stmt (Maybe Stmt)
  | SWhile Expr Stmt
  | SDoWhile Stmt Expr
  | SMacroCall Name [Expr]
  | SEmpty
  deriving (Eq, Show)

data UnaryOp = UNeg | UBitNot | ULogNot
  deriving (Eq, Ord, Show)

data BinaryOp
  = BAdd | BSub
  | BAnd | BOr | BXor
  | BShl | BShr
  | BEq | BNe | BLt | BLe | BGt | BGe
  | BLogAnd | BLogOr
  deriving (Eq, Ord, Show)

data Expr
  = ELit Int
  | EVar Name
  | EUnary UnaryOp Expr
  | EBinary BinaryOp Expr Expr
  deriving (Eq, Show)
