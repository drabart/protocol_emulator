-- | Assign physical registers to virtual registers with simple graph coloring
-- and spill to stack slots in data memory when needed.
module Passes.AssignHomes
  ( assignHomes
  ) where

import Data.List (sortOn)
import qualified Data.Map.Strict as M
import qualified Data.Set as S

import IL.Asm
import IL.Cfg (Label)
import Target.PE16.ISA

assignHomes :: Asm -> Either String AsmHomes
assignHomes asm = do
  let code = asmCode asm
      (exe, labelPos) = stripLabels code
      n = length exe
  if n > 250000
    then Left "program too large for register allocation"
    else do
      let succMap = buildSucc exe labelPos n
          (useMap, defMap) = buildUseDef exe
          (_liveIn, liveOut) = liveness n succMap useMap defMap
          graph = buildInterference exe useMap liveOut (allVRegs asm exe)
          colored = colorGraph graph
          uncolored = [v | v <- M.keys graph, not (M.member v colored)]
          slots = M.fromList (zip uncolored [0 ..])
          homes = M.union
            (M.map (HomeReg . (!!) allocatableRegs) colored)
            (M.map HomeSlot slots)
          code' = concatMap (rewriteInstr homes) code
      pure AsmHomes
        { ahCode = code'
        , ahHomes = homes
        , ahVarToVReg = asmVarToVReg asm
        , ahSlotCount = length uncolored
        }

stripLabels :: [AInstr] -> ([AInstr], M.Map Label Int)
stripLabels = go 0 M.empty []
  where
    go _ labs acc [] = (reverse acc, labs)
    go n labs acc (i:is) = case i of
      ALabel l -> go n (M.insert l n labs) acc is
      _        -> go (n + 1) labs (i : acc) is

allVRegs :: Asm -> [AInstr] -> [VReg]
allVRegs asm exe =
  S.toList $ S.fromList $
    M.elems (asmVarToVReg asm)
    ++ concatMap instrVRegs exe

instrVRegs :: AInstr -> [VReg]
instrVRegs i = case i of
  ALabel _ -> []
  ALi16 d _ -> [d]
  AMov d s -> [d, s]
  AAlu _ d s -> [d, s]
  ACmp a b -> [a, b]
  ABcc _ _ -> []
  AJmp _ -> []
  AHalt -> []
  ANop -> []

buildSucc :: [AInstr] -> M.Map Label Int -> Int -> M.Map Int [Int]
buildSucc exe labelPos n =
  M.fromList [ (i, succs i) | i <- [0 .. n - 1] ]
  where
    succs i =
      let next = [i + 1 | i + 1 < n]
          target l = maybe [] (:[]) (M.lookup l labelPos)
      in case exe !! i of
           AJmp l -> target l
           ABcc _ l -> target l ++ next
           AHalt -> []
           _ -> next

buildUseDef :: [AInstr] -> (M.Map Int (S.Set VReg), M.Map Int (S.Set VReg))
buildUseDef exe =
  (M.fromList [(i, uses (exe !! i)) | i <- [0 .. length exe - 1]]
  ,M.fromList [(i, defs (exe !! i)) | i <- [0 .. length exe - 1]])
  where
    uses i = case i of
      ALi16 _ _ -> S.empty
      AMov _ s -> S.singleton s
      AAlu _ d s -> S.fromList [d, s]
      ACmp a b -> S.fromList [a, b]
      _ -> S.empty
    defs i = case i of
      ALi16 d _ -> S.singleton d
      AMov d _ -> S.singleton d
      AAlu _ d _ -> S.singleton d
      _ -> S.empty

liveness :: Int
         -> M.Map Int [Int]
         -> M.Map Int (S.Set VReg)
         -> M.Map Int (S.Set VReg)
         -> (M.Map Int (S.Set VReg), M.Map Int (S.Set VReg))
liveness n succMap useMap defMap = fix M.empty M.empty
  where
    fix li lo =
      let (li', lo') = foldl step (li, lo) (reverse [0 .. n - 1])
      in if li' == li && lo' == lo
           then (li', lo')
           else fix li' lo'
    step (inM, outM) i =
      let succs = M.findWithDefault [] i succMap
          outSet = S.unions [ M.findWithDefault S.empty s inM | s <- succs ]
          useSet = M.findWithDefault S.empty i useMap
          defSet = M.findWithDefault S.empty i defMap
          inSet = S.union useSet (S.difference outSet defSet)
      in (M.insert i inSet inM, M.insert i outSet outM)

buildInterference :: [AInstr]
                  -> M.Map Int (S.Set VReg)
                  -> M.Map Int (S.Set VReg)
                  -> [VReg]
                  -> M.Map VReg (S.Set VReg)
buildInterference exe _useMap liveOut vars0 =
  foldl addInstr initGraph (zip [0 ..] exe)
  where
    initGraph = M.fromList [(v, S.empty) | v <- vars0]

    addInstr g (i, instr) =
      let defs = defOf instr
          uses = useOf instr
          outSet = M.findWithDefault S.empty i liveOut
          g1 = foldl (addEdgesTo outSet) g defs
          -- All operands of an instruction must be distinct virtual registers
          -- unless they are literally the same vreg. This enforces two-address
          -- operand constraints before coloring.
          ops = S.toList (S.union defs uses)
          g2 = foldl (\gg (a, b) -> if a == b then gg else addEdge gg a b)
                 g1 [(a, b) | a <- ops, b <- ops]
      in g2

    addEdgesTo live g d =
      foldl (\gg v -> if v == d then gg else addEdge gg d v) g (S.toList live)

    defOf instr = case instr of
      ALi16 d _ -> S.singleton d
      AMov d _ -> S.singleton d
      AAlu _ d _ -> S.singleton d
      _ -> S.empty
    useOf instr = case instr of
      AMov _ s -> S.singleton s
      AAlu _ d s -> S.fromList [d, s]
      ACmp a b -> S.fromList [a, b]
      _ -> S.empty

addEdge :: M.Map VReg (S.Set VReg) -> VReg -> VReg -> M.Map VReg (S.Set VReg)
addEdge g a b =
  let g1 = M.insertWith S.union a (S.singleton b) g
  in M.insertWith S.union b (S.singleton a) g1

colorGraph :: M.Map VReg (S.Set VReg) -> M.Map VReg Int
colorGraph graph = foldl assign M.empty ordered
  where
    ordered = map fst $ sortOn (\(_, nb) -> negate (S.size nb)) (M.toList graph)
    nColors = length allocatableRegs
    assign colored v =
      let used = S.fromList
            [ c | nb <- S.toList (M.findWithDefault S.empty v graph)
                , Just c <- [M.lookup nb colored] ]
          avail = [c | c <- [0 .. nColors - 1], not (c `S.member` used)]
      in case avail of
           (c:_) -> M.insert v c colored
           [] -> colored

rewriteInstr :: M.Map VReg Home -> AInstr -> [HInstr]
rewriteInstr homes instr = case instr of
  ALabel l -> [HLabel l]
  ALi16 d val -> case homeOf d of
    HomeReg r -> [HLi16 r val]
    HomeSlot s -> [HLi16 s1 val, HSlotStore s s1]
  AMov d s ->
    let (pre, srcReg) = loadOperand s s1
        dst = case homeOf d of
          HomeReg r -> [HMov r srcReg]
          HomeSlot sl -> [HSlotStore sl srcReg]
    in pre ++ dst
  AAlu op d s ->
    let (preD, dstReg) = case homeOf d of
          HomeReg r -> ([], r)
          HomeSlot sl -> ([HSlotLoad s1 sl], s1)
        (preS, srcReg)
          | d == s = ([], dstReg)
          | otherwise =
              case homeOf s of
                HomeReg r -> ([], r)
                HomeSlot sl ->
                  let scratch = if dstReg == s1 then s2 else s1
                  in ([HSlotLoad scratch sl], scratch)
        postD = case homeOf d of
          HomeReg _ -> []
          HomeSlot sl -> [HSlotStore sl dstReg]
    in preD ++ preS ++ [HAlu op dstReg srcReg] ++ postD
  ACmp a b ->
    let (preA, ra) = loadOperand a s1
        (preB, rb)
          | a == b = ([], ra)
          | otherwise = case homeOf b of
              HomeReg r -> ([], r)
              HomeSlot sl ->
                let scratch = if ra == s1 then s2 else s1
                in ([HSlotLoad scratch sl], scratch)
    in preA ++ preB ++ [HCmp ra rb]
  ABcc c l -> [HBcc c l]
  AJmp l -> [HJmp l]
  AHalt -> [HHalt]
  ANop -> [HNop]
  where
    s1 = fst spillScratchRegs
    s2 = snd spillScratchRegs
    homeOf v = M.findWithDefault (error ("no home for vreg " ++ show v)) v homes
    loadOperand v scratch = case homeOf v of
      HomeReg r -> ([], r)
      HomeSlot sl -> ([HSlotLoad scratch sl], scratch)
