module Main (main) where

import System.Environment (getArgs)
import System.Exit (exitFailure, exitSuccess)
import System.IO (hPutStrLn, stderr)

import Lib

main :: IO ()
main = do
  args <- getArgs
  case args of
    [] -> do
      hPutStrLn stderr usage
      exitFailure
    ["--help"] -> putStrLn usage >> exitSuccess
    [input] -> do
      res <- compileFile input
      case res of
        Left err -> do
          hPutStrLn stderr err
          exitFailure
        Right out -> do
          let base = outputBase input
              hexPath = base ++ ".hex"
              lstPath = base ++ ".lst"
          writeFile hexPath (renderHex (coImage out))
          writeFile lstPath (renderListing out)
          let rep = coReport out
          putStrLn ("wrote " ++ hexPath ++ " (" ++ show (crWords rep) ++ " words)")
          putStrLn ("wrote " ++ lstPath ++ " (" ++ show (crSlotCount rep)
                    ++ " spill slots, " ++ show (crDataBytes rep) ++ " data bytes)")
    _ -> do
      hPutStrLn stderr usage
      exitFailure

usage :: String
usage = unlines
  [ "usage: a-sick-compiler-exe INPUT.asick"
  , "  Compiles one source file to INPUT.hex and INPUT.lst."
  ]
