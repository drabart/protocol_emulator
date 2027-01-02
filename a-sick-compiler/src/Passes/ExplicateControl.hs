-- | Explicate control: structured ANF statements to a CFG of basic blocks.
module Passes.ExplicateControl
  ( explicateControl
  ) where

import qualified Data.Map.Strict as M
import IL.Cfg
import IL.Core (w16)
import IL.CoreANF
import Util.State

type ES = (Int, M.Map Label Block)

type Gen a = State ES a

freshLabel :: Gen Label
freshLabel = do
  (n, m) <- get
  put (n + 1, m)
  pure ("L" ++ show n)

addBlock :: Label -> Block -> Gen ()
addBlock l b = do
  (n, m) <- get
  put (n, M.insert l b m)

explicateControl :: [AStmt] -> Cfg
explicateControl stmts =
  let (cfg, _) = runState (build stmts) (0, M.empty)
  in cfg
  where
    build ss = do
      exitL <- freshLabel
      addBlock exitL (Block [] THalt)
      entry <- expl ss exitL
      (_, blocks) <- get
      pure (Cfg entry blocks)

simpleOf :: AStmt -> Maybe SimpleStmt
simpleOf st = case st of
  AAssign n w a -> Just (SSet n w a)
  AUnary n w op a -> Just (SUnary n w op a)
  ABinary n w op a b -> Just (SBin n w op a b)
  _ -> Nothing

-- | Compile a statement list whose continuation is the block @cont@.
-- Returns the label of the block sequence's entry.
expl :: [AStmt] -> Label -> Gen Label
expl stmts cont = go [] stmts
  where
    go acc [] = do
      lbl <- freshLabel
      addBlock lbl (Block (reverse acc) (TGoto cont))
      pure lbl

    go acc (st:ss) =
      case simpleOf st of
        Just sm -> go (sm : acc) ss
        Nothing -> do
          restEntry <- expl ss cont
          case st of
            ACompare t rel a b -> do
              lT <- freshLabel
              lF <- freshLabel
              addBlock lT (Block [SSet t w16 (ALit 1)] (TGoto restEntry))
              addBlock lF (Block [SSet t w16 (ALit 0)] (TGoto restEntry))
              finish acc (TIfRel rel a b lT lF)
            AIf atom t f -> do
              lT <- expl t restEntry
              lF <- expl f restEntry
              finish acc (TIf atom lT lF)
            AWhile condStmts atom body -> do
              testL <- freshLabel
              condEntry <- expl condStmts testL
              bodyL <- expl body condEntry
              addBlock testL (Block [] (TIf atom bodyL restEntry))
              finish acc (TGoto condEntry)
            ADoWhile body condStmts atom -> do
              testL <- freshLabel
              condEntry <- expl condStmts testL
              bodyL <- expl body condEntry
              addBlock testL (Block [] (TIf atom bodyL restEntry))
              finish acc (TGoto bodyL)
            _ -> do
              l <- freshLabel
              addBlock l (Block (reverse acc) (TGoto restEntry))
              pure l
      where
        finish a term = do
          lbl <- freshLabel
          addBlock lbl (Block (reverse a) term)
          pure lbl
