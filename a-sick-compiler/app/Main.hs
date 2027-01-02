module Main (main) where

import Data.List (isPrefixOf)
import System.Environment (getArgs)
import System.Exit (exitFailure, exitSuccess)
import System.IO (hPutStrLn, stderr)

import Lib

data Options = Options
  { optInput   :: FilePath
  , optListing :: Bool
  }

main :: IO ()
main = do
  args <- getArgs
  case args of
    ["--help"] -> putStrLn usage >> exitSuccess
    ["-h"]     -> putStrLn usage >> exitSuccess
    _ -> case parseArgs args of
      Left err -> do
        hPutStrLn stderr err
        hPutStrLn stderr usage
        exitFailure
      Right opts -> do
        res <- compileFile (optInput opts)
        case res of
          Left err -> do
            hPutStrLn stderr err
            exitFailure
          Right out -> do
            let base = outputBase (optInput opts)
                hexPath = base ++ ".hex"
            writeFile hexPath (renderHex (coImage out))
            let rep = coReport out
            putStrLn ("wrote " ++ hexPath ++ " (" ++ show (crWords rep) ++ " words)")
            if optListing opts
              then do
                let lstPath = base ++ ".lst"
                writeFile lstPath (renderListing out)
                putStrLn ("wrote " ++ lstPath ++ " (" ++ show (crSlotCount rep)
                          ++ " spill slots, " ++ show (crDataBytes rep) ++ " data bytes)")
              else pure ()

parseArgs :: [String] -> Either String Options
parseArgs = go False Nothing
  where
    go listing input [] =
      case input of
        Nothing -> Left "missing input file"
        Just f  -> Right (Options f listing)
    go listing input (a:as)
      | a `elem` ["--listing", "-l"] = go True input as
      | a `elem` ["--help", "-h"] =
          Left "help was requested; usage follows"
      | "-" `isPrefixOf` a = Left ("unknown option: " ++ a)
      | otherwise =
          case input of
            Nothing -> go listing (Just a) as
            Just _  -> Left ("unexpected extra argument: " ++ a)

usage :: String
usage = unlines
  [ "usage: a-sick-compiler-exe [--listing|-l] INPUT.asick"
  , "  Compiles one source file to INPUT.hex."
  , "  --listing, -l   also emit INPUT.lst (disassembly and allocation report)"
  ]
