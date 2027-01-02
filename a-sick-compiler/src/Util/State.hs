-- | Tiny state monad used to avoid an mtl dependency.
module Util.State
  ( State(..)
  , runState
  , evalState
  , get
  , put
  , modify
  ) where

newtype State s a = State { unState :: s -> (a, s) }

runState :: State s a -> s -> (a, s)
runState = unState

evalState :: State s a -> s -> a
evalState m s = fst (runState m s)

instance Functor (State s) where
  fmap f (State g) = State $ \s -> let (a, s') = g s in (f a, s')

instance Applicative (State s) where
  pure a = State $ \s -> (a, s)
  State f <*> State g = State $ \s ->
    let (h, s') = f s
        (a, s'') = g s'
    in (h a, s'')

instance Monad (State s) where
  State g >>= f = State $ \s ->
    let (a, s') = g s
    in unState (f a) s'

get :: State s s
get = State $ \s -> (s, s)

put :: s -> State s ()
put s = State $ \_ -> ((), s)

modify :: (s -> s) -> State s ()
modify f = State $ \s -> ((), f s)
