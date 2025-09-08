(* GreenToken Wolfram Analytics *)
(* Reads data/records.csv produced by the backend's /api/export *)

input = FileNameJoin[{"data","records.csv"}];
outDir = FileNameJoin[{"analytics","out"}];

If[!DirectoryQ[outDir], CreateDirectory[outDir, CreateIntermediateDirectories->True]];

data = Import[input,"CSV"];
If[data === $Failed || Length[data] < 2,
  Print["No data rows found in ", input, ". Make sure you've exported CSV first."];
  Exit[1];
];

header = First[data];
rows = Rest[data];

toAssoc[row_] := AssociationThread[header -> row];
assocs = toAssoc /@ rows;

(* Normalize numeric + date fields *)
assocs = Map[
  Function[a,
    a["grams"]     = ToExpression[a["grams"]];
    a["timestamp"] = ToExpression[a["timestamp"]];
    a["date"]      = DateObject @ FromUnixTime[a["timestamp"]];
    a
  ],
  assocs
];

total = Total[assocs[[All, "grams"]]];

byMaterial = Normal @ GroupBy[assocs, #material &, Total[#[[All,"grams"]] &]];
byAddress  = Normal @ GroupBy[assocs, #address  &, Total[#[[All,"grams"]] &]];
byDay      = Normal @ GroupBy[assocs,
                DateValue[#date, {"Year","Month","Day"}] &,
                Total[#[[All,"grams"]] &]];
ts = Sort @ KeyValueMap[{ DateObject @ #1, #2 }&, byDay];

(* Charts *)
matChart = BarChart[
  SortBy[Normal @ byMaterial, Last],
  ChartLabels -> Placed[ Keys @ SortBy[byMaterial, Last], {0.5, 0}],
  AxesLabel   -> {"Material", "Grams"},
  ImageSize   -> 900,
  PlotLabel   -> "Recycled by Material (grams)"
];

addrTop   = TakeLargestBy[byAddress, Identity, UpTo[5]];
addrChart = BarChart[
  Values @ addrTop,
  ChartLabels -> Placed[ Keys @ addrTop, {0.5, 0}],
  AxesLabel   -> {"Address", "Grams"},
  ImageSize   -> 900,
  PlotLabel   -> "Top Recyclers (grams)"
];

trend = DateListPlot[
  ts,
  Joined     -> True,
  PlotRange  -> All,
  AxesLabel  -> {"Date", "Grams per day"},
  ImageSize  -> 900,
  PlotLabel  -> "Daily Recycling Trend"
];

Export[FileNameJoin[{outDir, "by_material.png"}],   matChart];
Export[FileNameJoin[{outDir, "top_recyclers.png"}], addrChart];
Export[FileNameJoin[{outDir, "trend.png"}],         trend];

summary = <|
  "totalGrams"   -> total,
  "kg"           -> N @ Round[total/1000., 0.001],
  "records"      -> Length @ assocs,
  "materials"    -> byMaterial,
  "topRecyclers" -> addrTop
|>;
Export[FileNameJoin[{outDir, "summary.json"}], summary, "JSON"];

Print["Wrote analytics to ", outDir];
