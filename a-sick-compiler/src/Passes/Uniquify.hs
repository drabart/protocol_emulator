-- | Uniquify variable names. Top-level names are kept when unambiguous;
-- shadowed or nested declarations get fresh names.
module Passes.Uniquify
  ( uniquify
  ) where

import qualified Data.Map.Strict as M
import IL.Core
import Util.State

uniquify :: Core -> Core
uniquify (Core entry) = Core (evalState (go True M.empty entry) 0)

fresh :: String -> State Int String
fresh base = do
  n <- get
  put (n + 1)
  pure (base ++ "$u" ++ show n)

go :: Bool -> M.Map Ident Ident -> [Stmt] -> State Int [Stmt]
go _ _ [] = pure []
go top env (st:rest) = do
  (out, env') <- one top env st
  more <- go top env' rest
  pure (out ++ more)

one :: Bool -> M.Map Ident Ident -> Stmt
    -> State Int ([Stmt], M.Map Ident Ident)
one top env st = case st of
  SDecl n _w me -> do
    me' <- mapM (uniqExpr env) me
    case M.lookup n env of
      Nothing ->
        let n' = n
        in pure ([SDecl n' _w me'], M.insert n n' env)
      Just _ -> do
        n' <- fresh n
        pure ([SDecl n' _w me'], M.insert n n' env)

  SAssign n w e -> do
    e' <- uniqExpr env e
    let n' = M.findWithDefault n n env
    pure ([SAssign n' w e'], env)

  SIf c t e -> do
    c' <- uniqExpr env c
    t' <- go False env t
    e' <- go False env e
    pure ([SIf c' t' e'], env)

  SWhile c b -> do
    c' <- uniqExpr env c
    b' <- go False env b
    pure ([SWhile c' b'], env)

  SDoWhile b c -> do
    b' <- go False env b
    c' <- uniqExpr env c
    pure ([SDoWhile b' c'], env)

  SBlock ss -> do
    inner <- if top
               then go False env ss
               else go False env ss
    pure ([SBlock inner], env)
  where
    _keepTop = top

uniqExpr :: M.Map Ident Ident -> Expr -> State Int Expr
uniqExpr env e = case e of
  ELit n -> pure (ELit n)
  EVar n w -> pure (EVar (M.findWithDefault n n env) w)
  EUnary op x -> EUnary op <$> uniqExpr env x
  EBin op a b -> EBin op <$> uniqExpr env a <*> uniqExpr env b
