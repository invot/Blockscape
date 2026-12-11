class_name CommunityCosts
extends RefCounted
## Integer-cent unit costs for a planner quote (DESIGN.md §7, §8). No float money.
##
## Calibration: `data/RoadProfile.gd` prices a finished square metre of surface and
## derives cents per centreline metre in recompute_cost(). Its default street profile
## (1+1 lanes x 3.4 m, parallel parking both sides, 2 m sidewalks) is
##   11.6 m asphalt x 220 c/m² + 4.0 m sidewalk x 380 c/m² = 4 072 c/m.
## Everything below is expressed against that so a planner plan lands in the same
## order of magnitude as building the same streets by hand:
##
## - TRENCH_CENTS_PER_M 1 800: utility trenching is ~44 % of the street surface cost
##   per metre, which is where the real budget sits for a greenfield street.
## - JUNCTION_CENTS 45 000: a junction's curb returns and paved apron cost roughly
##   the same as 11 m of street (45 000 / 4 072 ≈ 11 m).
## - EARTHWORK_CENTS_PER_M3 450: 15.6 m of street at 0.30 m cut-and-fill is 4.68 m³
##   per metre, i.e. ~2 106 c/m of grading, ~52 % of the street cost.
## - PATH_CENTS_PER_M 1 216: the road lane's walkway profile is a 3.2 m ribbon
##   (1.6 + 1.6 sidewalk) at 380 c/m², so a path metre costs exactly a path metre.
## - BASE_LOT_SURVEY_CENTS 12 500: ~3 m of local street per lot. 120 lots survey for
##   1 500 000 c against roughly 1 000 m of street at 4 072 000 c; with street,
##   trench, grading, junctions and paths a typical 120-lot plan quotes ~10.6 M c,
##   about 2.6x the raw street cost — same order, not the same number.
##
## CP2.2 owns the quote function; this file is the config it reads.

## Per lot, one-off survey and legal subdivision fee.
const BASE_LOT_SURVEY_CENTS := 12_500
## Per new junction (curb returns, apron, markings).
const JUNCTION_CENTS := 45_000
## Per metre of new street carrying utilities.
const TRENCH_CENTS_PER_M := 1_800
## Per cubic metre of cut and fill under streets.
const EARTHWORK_CENTS_PER_M3 := 450
## Per metre of bike or walk path.
const PATH_CENTS_PER_M := 1_216
