-- | Desugar surface syntax into typed Core: constants, macros, widths, and
-- deterministic initializers.
module Passes.Desugar
  ( desugar
  ) where

import Control.Monad (foldM, forM)
import Data.Bits ((.&.), (.|.), complement, shiftL, shiftR, xor)
import qualified Data.Map.Strict as M
import qualified Data.Set as S

import Language.Syntax
import qualified IL.Core as C

data MacroDef = MacroDef [MacroParam] [Stmt]

-- | Small checked state monad for macro expansion and fresh names.
newtype Gen a = Gen { unGen :: Int -> Either String (a, Int) }

instance Functor Gen where
  fmap f (Gen g) = Gen $ \n -> do
    (a, n') <- g n
    pure (f a, n')

instance Applicative Gen where
  pure a = Gen $ \n -> Right (a, n)
  Gen gf <*> Gen ga = Gen $ \n -> do
    (f, n1) <- gf n
    (a, n2) <- ga n1
    pure (f a, n2)

instance Monad Gen where
  Gen ga >>= f = Gen $ \n -> do
    (a, n1) <- ga n
    unGen (f a) n1

genFail :: String -> Gen a
genFail msg = Gen $ \_ -> Left msg

freshNameGen :: String -> Gen String
freshNameGen base = Gen $ \n -> Right (base ++ "$" ++ show n, n + 1)

runGen :: Gen a -> Either String a
runGen (Gen g) = fst <$> g 0

desugar :: Surface -> Either String C.Core
desugar (Surface items) = do
  consts <- buildConsts defaultConsts items
  widths <- collectTopVars items
  macros <- collectMacros items
  let programs = [body | TProgram _ body <- items]
  entryBody <- case programs of
    []  -> Left "no @entry program found"
    [b] -> Right b
    _   -> Left "multiple entry programs found"
  let prolog = [(n, ty, ini) | TVarDecl n ty ini <- items]
  expandedBody <- runGen (expandStmts macros S.empty entryBody)
  globals <- mapM (resolveProlog consts widths) prolog
  body <- resolveStmts consts widths expandedBody
  pure (C.Core (globals ++ body))

defaultConsts :: M.Map String Int
defaultConsts = M.fromList
  [ ("LOW", 0), ("HIGH", 1), ("WRITE", 0), ("READ", 1)
  , ("OK", 0), ("NACK_ADDRESS", 1), ("NACK_DATA", 2)
  , ("BAD_SEGMENT_COUNT", 3)
  ]

buildConsts :: M.Map String Int -> [TopItem] -> Either String (M.Map String Int)
buildConsts = foldM step
  where
    step env (TConst mty name expr) = do
      v <- evalConst env expr
      let v' = case mty of
                 Just TU8   -> v .&. 0xFF
                 Just TU16  -> v .&. 0xFFFF
                 Just TBool -> if v == 0 then 0 else 1
                 Nothing    -> v .&. 0xFFFF
      if M.member name env && not (name `elem` map fst (M.toList defaultConsts))
        then Left ("duplicate constant " ++ name)
        else Right (M.insert name v' env)
    step env _ = Right env

collectTopVars :: [TopItem] -> Either String (M.Map String C.Width)
collectTopVars = foldM step M.empty
  where
    step env (TVarDecl name ty _) =
      if M.member name env
        then Left ("duplicate top-level variable " ++ name)
        else Right (M.insert name (typeWidth ty) env)
    step env _ = Right env

collectMacros :: [TopItem] -> Either String (M.Map String MacroDef)
collectMacros = foldM step M.empty
  where
    step env (TMacro name params body) =
      if M.member name env
        then Left ("duplicate macro " ++ name)
        else Right (M.insert name (MacroDef params body) env)
    step env _ = Right env

typeWidth :: Type -> C.Width
typeWidth TU8 = C.w8
typeWidth TU16 = C.w16
typeWidth TBool = C.wBool

-- Macro expansion with hygienic local/parameter renaming. ----------------

expandStmts :: M.Map String MacroDef -> S.Set String -> [Stmt] -> Gen [Stmt]
expandStmts macros active stmts = concat <$> mapM (expandStmt macros active) stmts

expandOne :: M.Map String MacroDef -> S.Set String -> Stmt -> Gen Stmt
expandOne macros active st = do
  xs <- expandStmt macros active st
  pure $ case xs of
    []  -> SEmpty
    [x] -> x
    _   -> SBlock xs

expandStmt :: M.Map String MacroDef -> S.Set String -> Stmt -> Gen [Stmt]
expandStmt macros active st = case st of
  SBlock ss -> do
    ss' <- expandStmts macros active ss
    pure [SBlock ss']
  SIf c t me -> do
    t' <- expandOne macros active t
    me' <- case me of
             Nothing -> pure Nothing
             Just e  -> Just <$> expandOne macros active e
    pure [SIf c t' me']
  SWhile c b -> do
    b' <- expandOne macros active b
    pure [SWhile c b']
  SDoWhile b c -> do
    b' <- expandOne macros active b
    pure [SDoWhile b' c]
  SMacroCall name args -> expandMacroCall macros active name args
  _ -> pure [st]

expandMacroCall :: M.Map String MacroDef -> S.Set String -> String -> [Expr]
                -> Gen [Stmt]
expandMacroCall macros active name args =
  case M.lookup name macros of
    Nothing -> genFail ("unknown macro " ++ name)
    Just (MacroDef params body)
      | name `S.member` active -> genFail ("recursive macro " ++ name)
      | length params /= length args ->
          genFail ("macro " ++ name ++ " expects " ++ show (length params)
                   ++ " argument(s), got " ++ show (length args))
      | otherwise -> do
          bindings <- forM (zip params args) $ \(MacroParam pname pty, arg) -> do
            fresh <- freshNameGen (pname ++ "$p")
            pure (pname, fresh, SVarDecl fresh pty (Just arg))
          let paramDecls = [d | (_, _, d) <- bindings]
              paramMap = M.fromList [(p, f) | (p, f, _) <- bindings]
          renamed <- renameStmts paramMap body
          expanded <- expandStmts macros (S.insert name active) renamed
          pure (paramDecls ++ expanded)

-- | Hygienic renaming of bindings inside one macro body.
renameStmts :: M.Map String String -> [Stmt] -> Gen [Stmt]
renameStmts env0 stmts = go env0 stmts
  where
    go _ [] = pure []
    go env (s:ss) = do
      (out, env') <- renameOne env s
      rest <- go env' ss
      pure (out ++ rest)

renameOne :: M.Map String String -> Stmt -> Gen ([Stmt], M.Map String String)
renameOne env st = case st of
  SVarDecl n ty ini -> do
    ini' <- mapM (renameExpr env) ini
    fresh <- freshNameGen (n ++ "$l")
    pure ([SVarDecl fresh ty ini'], M.insert n fresh env)
  SAssign n x -> do
    x' <- renameExpr env x
    pure ([SAssign (M.findWithDefault n n env) x'], env)
  SBlock ss -> do
    ss' <- renameStmts env ss
    pure ([SBlock ss'], env)
  SIf c t me -> do
    c' <- renameExpr env c
    t' <- renameOneStmt env t
    me' <- case me of
             Nothing -> pure Nothing
             Just x  -> Just <$> renameOneStmt env x
    pure ([SIf c' t' me'], env)
  SWhile c b -> do
    c' <- renameExpr env c
    b' <- renameOneStmt env b
    pure ([SWhile c' b'], env)
  SDoWhile b c -> do
    b' <- renameOneStmt env b
    c' <- renameExpr env c
    pure ([SDoWhile b' c'], env)
  SMacroCall m as -> do
    as' <- mapM (renameExpr env) as
    pure ([SMacroCall m as'], env)
  SEmpty -> pure ([SEmpty], env)

renameOneStmt :: M.Map String String -> Stmt -> Gen Stmt
renameOneStmt env st = do
  xs <- renameStmts env [st]
  pure $ case xs of
    []  -> SEmpty
    [x] -> x
    _   -> SBlock xs

renameExpr :: M.Map String String -> Expr -> Gen Expr
renameExpr env e = case e of
  ELit n -> pure (ELit n)
  EVar n -> pure (EVar (M.findWithDefault n n env))
  EUnary op x -> EUnary op <$> renameExpr env x
  EBinary op a b -> EBinary op <$> renameExpr env a <*> renameExpr env b

-- ---------------------------------------------------------------------
-- Resolve expanded surface statements to Core.

resolveProlog :: M.Map String Int -> M.Map String C.Width
              -> (String, Type, Maybe Expr) -> Either String C.Stmt
resolveProlog consts widths (n, ty, me) = do
  e <- case me of
         Nothing -> Right (C.ELit 0)
         Just se -> resolveExpr consts widths se
  pure (C.SDecl n (typeWidth ty) (Just e))

resolveStmts :: M.Map String Int -> M.Map String C.Width
             -> [Stmt] -> Either String [C.Stmt]
resolveStmts consts env0 = go env0
  where
    go _ [] = Right []
    go env (st:rest) = do
      (out, env') <- resolveOne consts env st
      more <- go env' rest
      pure (out ++ more)

resolveOne :: M.Map String Int -> M.Map String C.Width -> Stmt
            -> Either String ([C.Stmt], M.Map String C.Width)
resolveOne consts env st = case st of
  SEmpty -> Right ([], env)
  SVarDecl n ty me -> do
    e <- case me of
           Nothing -> Right (C.ELit 0)
           Just se -> resolveExpr consts env se
    pure ([C.SDecl n (typeWidth ty) (Just e)],
          M.insert n (typeWidth ty) env)
  SAssign n e -> do
    w <- maybe (Left ("undefined variable " ++ n)) Right (M.lookup n env)
    e' <- resolveExpr consts env e
    pure ([C.SAssign n w e'], env)
  SIf c t me -> do
    c' <- resolveExpr consts env c
    t' <- resolveStmts consts env [t]
    e' <- case me of
            Nothing -> Right []
            Just x  -> resolveStmts consts env [x]
    pure ([C.SIf c' t' e'], env)
  SWhile c b -> do
    c' <- resolveExpr consts env c
    b' <- resolveStmts consts env [b]
    pure ([C.SWhile c' b'], env)
  SDoWhile b c -> do
    c' <- resolveExpr consts env c
    b' <- resolveStmts consts env [b]
    pure ([C.SDoWhile b' c'], env)
  SBlock ss -> do
    inner <- resolveStmts consts env ss
    pure ([C.SBlock inner], env)
  SMacroCall n _ -> Left ("internal error: unexpanded macro call " ++ n)

resolveExpr :: M.Map String Int -> M.Map String C.Width
            -> Expr -> Either String C.Expr
resolveExpr consts env e = case e of
  ELit n -> Right (C.ELit (n .&. 0xFFFF))
  EVar n ->
    case M.lookup n consts of
      Just v -> Right (C.ELit (v .&. 0xFFFF))
      Nothing ->
        case M.lookup n env of
          Just w  -> Right (C.EVar n w)
          Nothing -> Left ("undefined identifier " ++ n)
  EUnary ULogNot x -> C.EBin C.BEq <$> resolveExpr consts env x <*> pure (C.ELit 0)
  EUnary op x -> do
    x' <- resolveExpr consts env x
    pure (C.EUnary (case op of UNeg -> C.UNeg; _ -> C.UBitNot) x')
  EBinary BLogAnd a b -> do
    a' <- boolize <$> resolveExpr consts env a
    b' <- boolize <$> resolveExpr consts env b
    pure (C.EBin C.BAnd a' b')
  EBinary BLogOr a b -> do
    a' <- boolize <$> resolveExpr consts env a
    b' <- boolize <$> resolveExpr consts env b
    pure (C.EBin C.BOr a' b')
  EBinary op a b -> do
    a' <- resolveExpr consts env a
    b' <- resolveExpr consts env b
    pure (C.EBin (mapOp op) a' b')
  where
    boolize x = C.EBin C.BNe x (C.ELit 0)

mapOp :: BinaryOp -> C.BinOp
mapOp op = case op of
  BAdd -> C.BAdd; BSub -> C.BSub
  BAnd -> C.BAnd; BOr -> C.BOr; BXor -> C.BXor
  BShl -> C.BShl; BShr -> C.BShr
  BEq -> C.BEq; BNe -> C.BNe; BLt -> C.BLt; BLe -> C.BLe
  BGt -> C.BGt; BGe -> C.BGe
  BLogAnd -> C.BAnd; BLogOr -> C.BOr

-- Constant expression evaluator.
evalConst :: M.Map String Int -> Expr -> Either String Int
evalConst env e = case e of
  ELit n -> Right n
  EVar n -> maybe (Left ("not a constant: " ++ n)) Right (M.lookup n env)
  EUnary op x -> do
    v <- evalConst env x
    pure $ case op of
      UNeg -> (-v) .&. 0xFFFF
      UBitNot -> complement v .&. 0xFFFF
      ULogNot -> if v == 0 then 1 else 0
  EBinary op a b -> do
    x <- evalConst env a
    y <- evalConst env b
    pure $ case op of
      BAdd -> (x + y) .&. 0xFFFF
      BSub -> (x - y) .&. 0xFFFF
      BAnd -> x .&. y
      BOr  -> x .|. y
      BXor -> xor x y
      BShl -> (x `shiftL` (y .&. 15)) .&. 0xFFFF
      BShr -> (x .&. 0xFFFF) `shiftR` (y .&. 15)
      BEq -> if x == y then 1 else 0
      BNe -> if x /= y then 1 else 0
      BLt -> if x < y then 1 else 0
      BLe -> if x <= y then 1 else 0
      BGt -> if x > y then 1 else 0
      BGe -> if x >= y then 1 else 0
      BLogAnd -> if x /= 0 && y /= 0 then 1 else 0
      BLogOr -> if x /= 0 || y /= 0 then 1 else 0
