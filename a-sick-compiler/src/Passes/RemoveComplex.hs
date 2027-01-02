-- | Remove complex operands: convert Core to A-normal form.
module Passes.RemoveComplex
  ( removeComplex
  ) where

import Data.Bits ((.&.))
import IL.Core
import IL.CoreANF
import Util.State

removeComplex :: Core -> [AStmt]
removeComplex (Core stmts) = evalState (concat <$> mapM rmStmt stmts) 0

freshTemp :: State Int Ident
freshTemp = do
  n <- get
  put (n + 1)
  pure ("__t" ++ show n)

rmStmt :: Stmt -> State Int [AStmt]
rmStmt st = case st of
  SDecl n w me -> do
    (ss, a) <- rmExpr (maybe (ELit 0) id me)
    pure (ss ++ [AAssign n w a])
  SAssign n w e -> do
    (ss, a) <- rmExpr e
    pure (ss ++ [AAssign n w a])
  SIf c t e -> do
    (cs, ca) <- rmExpr c
    t' <- concat <$> mapM rmStmt t
    e' <- concat <$> mapM rmStmt e
    pure (cs ++ [AIf ca t' e'])
  SWhile c b -> do
    (cs, ca) <- rmExpr c
    b' <- concat <$> mapM rmStmt b
    pure [AWhile cs ca b']
  SDoWhile b c -> do
    b' <- concat <$> mapM rmStmt b
    (cs, ca) <- rmExpr c
    pure [ADoWhile b' cs ca]
  SBlock ss -> concat <$> mapM rmStmt ss

rmExpr :: Expr -> State Int ([AStmt], Atom)
rmExpr e = case e of
  ELit n -> pure ([], ALit (n .&. 0xFFFF))
  EVar n _ -> pure ([], AVar n)
  EUnary op x -> do
    (ss, a) <- rmExpr x
    t <- freshTemp
    pure (ss ++ [AUnary t w16 op a], AVar t)
  EBin op x y -> do
    (sx, ax) <- rmExpr x
    (sy, ay) <- rmExpr y
    t <- freshTemp
    st <- case relOf op of
      Just rel -> pure (ACompare t rel ax ay)
      Nothing  -> pure (ABinary t w16 op ax ay)
    pure (sx ++ sy ++ [st], AVar t)

relOf :: BinOp -> Maybe ARel
relOf op = case op of
  BEq -> Just REq
  BNe -> Just RNe
  BLt -> Just RLt
  BLe -> Just RLe
  BGt -> Just RGt
  BGe -> Just RGe
  _   -> Nothing
