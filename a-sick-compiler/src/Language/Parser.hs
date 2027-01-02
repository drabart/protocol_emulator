-- | Megaparsec lexer and parser for the a-sick-compiler surface language.
module Language.Parser
  ( parseSurface
  ) where

import Control.Monad (void)
import Control.Monad.Combinators.Expr
import Data.Char (isAlpha, isAlphaNum, isDigit)
import Data.Text (Text)
import qualified Data.Text as T
import Data.Void (Void)
import Numeric (readHex, readOct)
import Text.Megaparsec
import Text.Megaparsec.Char
import qualified Text.Megaparsec.Char.Lexer as L

import Language.Syntax

type Parser = Parsec Void Text

-- | Parse a complete source file.
parseSurface :: FilePath -> Text -> Either String Surface
parseSurface file src =
  case runParser (sc *> pSurface <* eof) file src of
    Left err -> Left (errorBundlePretty err)
    Right s  -> Right s

sc :: Parser ()
sc = L.space space1 (L.skipLineComment (T.pack "//")) (L.skipBlockComment (T.pack "/*") (T.pack "*/"))

lexeme :: Parser a -> Parser a
lexeme = L.lexeme sc

symbol :: String -> Parser String
symbol s = lexeme (T.unpack <$> string' (T.pack s))

reservedNames :: [String]
reservedNames =
  [ "const", "enum", "pin", "fifo", "inline", "macro"
  , "program", "if", "else", "while", "do", "for", "loop"
  , "repeat", "break", "continue", "return", "reg", "counter"
  , "shift_out", "shift_in", "u8", "u16", "bool", "true", "false"
  , "into"
  ]

identifier :: Parser String
identifier = lexeme $ try $ do
  c <- letterChar
  cs <- T.unpack <$> takeWhileP (Just "identifier character") (\x -> isAlphaNum x || x == '_')
  let s = c : cs
  if s `elem` reservedNames
    then fail ("reserved word " ++ show s ++ " cannot be used as an identifier")
    else pure s

reserved :: String -> Parser ()
reserved w = void $ lexeme $ try $ string' (T.pack w) <* notFollowedBy identCont
  where
    identCont = satisfy (\c -> isAlphaNum c || c == '_')

pSurface :: Parser Surface
pSurface = Surface <$> many pTopItem

pTopItem :: Parser TopItem
pTopItem =
  choice
    [ pConst
    , pMacro
    , pProgram
    , pTopVar
    ]

-- | Optional @const@ type, e.g. @const u8 X = 1;@ or @const X = 1;@.
pConst :: Parser TopItem
pConst = do
  reserved "const"
  ty <- optional (try (pType <* lookAhead identifierStart))
  name <- identifier
  void $ symbol "="
  e <- pExpr
  void $ symbol ";"
  pure (TConst ty name e)

identifierStart :: Parser ()
identifierStart = void $ lookAhead (satisfy (\c -> isAlpha c || c == '_'))

pType :: Parser Type
pType =
  choice
    [ TU8  <$ reserved "u8"
    , TU16 <$ reserved "u16"
    , TBool <$ reserved "bool"
    ]

pTopVar :: Parser TopItem
pTopVar = do
  ty <- pType
  name <- identifier
  ini <- optional (symbol "=" *> pExpr)
  void $ symbol ";"
  pure (TVarDecl name ty ini)

pMacro :: Parser TopItem
pMacro = do
  reserved "inline"
  reserved "macro"
  name <- identifier
  params <- parens (commaSep pMacroParam)
  body <- pBlockContents
  pure (TMacro name params body)

commaSep :: Parser a -> Parser [a]
commaSep p = p `sepBy` symbol ","

pMacroParam :: Parser MacroParam
pMacroParam = do
  ty <- pType
  name <- identifier
  pure (MacroParam name ty)

pProgram :: Parser TopItem
pProgram = do
  _ <- optional (symbol "@entry")
  reserved "program"
  name <- identifier
  body <- pBlockContents
  pure (TProgram name body)

pBlockContents :: Parser [Stmt]
pBlockContents = symbol "{" *> many pStmt <* symbol "}"

pStmt :: Parser Stmt
pStmt =
  choice
    [ SBlock <$> pBlockContents
    , pIf
    , pWhile
    , pDoWhile
    , SEmpty <$ symbol ";"
    , pLocalVar
    , pIdentStmt
    ]

pIf :: Parser Stmt
pIf = do
  reserved "if"
  c <- parens pExpr
  t <- pStmt
  e <- optional (reserved "else" *> pStmt)
  pure (SIf c t e)

pWhile :: Parser Stmt
pWhile = do
  reserved "while"
  c <- parens pExpr
  b <- pStmt
  pure (SWhile c b)

pDoWhile :: Parser Stmt
pDoWhile = do
  reserved "do"
  b <- pStmt
  reserved "while"
  c <- parens pExpr
  void $ symbol ";"
  pure (SDoWhile b c)

pLocalVar :: Parser Stmt
pLocalVar = do
  ty <- pType
  name <- identifier
  ini <- optional (symbol "=" *> pExpr)
  void $ symbol ";"
  pure (SVarDecl name ty ini)

pIdentStmt :: Parser Stmt
pIdentStmt = do
  name <- identifier
  choice
    [ do
        void $ symbol "++"
        void $ symbol ";"
        pure (SAssign name (EBinary BAdd (EVar name) (ELit 1)))
    , do
        void $ symbol "--"
        void $ symbol ";"
        pure (SAssign name (EBinary BSub (EVar name) (ELit 1)))
    , do
        void $ symbol "="
        e <- pExpr
        void $ symbol ";"
        pure (SAssign name e)
    , do
        args <- parens (commaSep pExpr)
        void $ symbol ";"
        pure (SMacroCall name args)
    ]

pExpr :: Parser Expr
pExpr = makeExprParser pUnary opTable

pUnary :: Parser Expr
pUnary = do
  mop <- optional (choice
    [ UNeg    <$ symbol "-"
    , UBitNot <$ symbol "~"
    , ULogNot <$ symbol "!"
    ])
  case mop of
    Nothing -> pTerm
    Just op -> EUnary op <$> pUnary

opTable :: [[Operator Parser Expr]]
opTable =
  [ [ InfixL (EBinary BLogOr <$ symbol "||") ]
  , [ InfixL (EBinary BLogAnd <$ symbol "&&") ]
  , [ InfixN (EBinary BEq <$ symbol "==")
    , InfixN (EBinary BNe <$ symbol "!=")
    , InfixN (EBinary BLt <$ symbol "<")
    , InfixN (EBinary BLe <$ symbol "<=")
    , InfixN (EBinary BGt <$ symbol ">")
    , InfixN (EBinary BGe <$ symbol ">=")
    ]
  , [ InfixL (EBinary BOr <$ symbol "|") ]
  , [ InfixL (EBinary BXor <$ symbol "^") ]
  , [ InfixL (EBinary BAnd <$ symbol "&") ]
  , [ InfixL (EBinary BShl <$ symbol "<<")
    , InfixL (EBinary BShr <$ symbol ">>")
    ]
  , [ InfixL (EBinary BAdd <$ symbol "+")
    , InfixL (EBinary BSub <$ symbol "-")
    ]
  ]

pTerm :: Parser Expr
pTerm =
  choice
    [ parens pExpr
    , pBool
    , ELit <$> pNumber
    , EVar <$> identifier
    ]

pBool :: Parser Expr
pBool =
  choice
    [ ELit 1 <$ reserved "true"
    , ELit 0 <$ reserved "false"
    ]

parens :: Parser a -> Parser a
parens = between (symbol "(") (symbol ")")

-- | Integer literals: decimal, 0x hex, 0b binary; underscores allowed.
pNumber :: Parser Int
pNumber = try $ lexeme $ do
  txtT <- takeWhile1P (Just "number") (\c -> isAlphaNum c || c == '_')
  let txt = T.unpack txtT
      clean = filter (/= '_') txt
  case clean of
    ('0':'x':rest) -> parseBase txt 16 rest
    ('0':'X':rest) -> parseBase txt 16 rest
    ('0':'b':rest) -> parseBin txt rest
    ('0':'B':rest) -> parseBin txt rest
    _ | not (null clean) && all isDigit clean -> pure (read clean)
      | otherwise -> fail ("invalid integer literal " ++ show txt)

parseBase :: String -> Int -> String -> Parser Int
parseBase txt base rest =
  case if base == 16 then readHex rest else readOct rest of
    [(n, "")] -> pure n
    _ -> fail ("invalid base-" ++ show base ++ " literal " ++ show txt)

parseBin :: String -> String -> Parser Int
parseBin txt rest
  | not (null rest) && all (`elem` "01") rest =
      pure (foldl' (\acc c -> acc * 2 + if c == '1' then 1 else 0) 0 rest)
  | otherwise = fail ("invalid binary literal " ++ show txt)
