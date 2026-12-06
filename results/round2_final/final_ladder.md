# Final ladder, round two (held-out seeds from 700000; 120-day cap)

Ordered by mean days survived under learning brains. Cheap bots, reader and best response: 200 seeds. Greedy: 60. Planner and Monte Carlo: 30.

| Mode | Bot | n | Mean days ±95% | Median | Lost by 30 | Reached cap | Crises | Adaptation index | Top op (share) | In band |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| on | idle | 200 | 14.0 ± 0.0 | 14 | 100% | 0% | 0.0 | – | None (0%) | yes |
| on | random | 200 | 21.8 ± 0.9 | 20 | 90% | 0% | 0.2 | 0.32 | cultivate (30%) | yes |
| on | spammer | 200 | 33.3 ± 1.6 | 29 | 52% | 0% | 2.9 | 0.01 | cultivate (99%) | yes |
| on | turtle | 200 | 36.2 ± 1.6 | 36 | 40% | 0% | 3.0 | 1.28 | lay_low (63%) | yes |
| on | drainer | 200 | 14.0 ± 0.0 | 14 | 100% | 0% | 0.0 | – | fundraise (67%) | no |
| on | rotator | 200 | 47.4 ± 2.5 | 51 | 24% | 0% | 5.5 | 0.53 | cultivate (97%) | yes |
| on | reader | 200 | 46.1 ± 1.3 | 46 | 6% | 0% | 5.0 | 0.95 | cultivate (82%) | no |
| on | best_response | 200 | 84.9 ± 2.0 | 85 | 0% | 0% | 12.0 | 0.95 | cultivate (65%) | no |
| static | idle | 200 | 14.0 ± 0.0 | 14 | 100% | 0% | 0.0 | – | None (0%) | yes |
| static | random | 200 | 23.2 ± 1.2 | 20 | 86% | 0% | 0.3 | 0.18 | cultivate (29%) | yes |
| static | spammer | 200 | 35.1 ± 1.6 | 34 | 46% | 0% | 3.2 | 0.13 | cultivate (99%) | yes |
| static | turtle | 200 | 56.8 ± 0.9 | 56 | 1% | 0% | 6.2 | 0.62 | lay_low (68%) | no |
| static | drainer | 200 | 14.0 ± 0.0 | 14 | 100% | 0% | 0.0 | – | fundraise (68%) | no |
| static | rotator | 200 | 78.9 ± 1.3 | 81 | 0% | 0% | 11.6 | 0.29 | cultivate (95%) | no |
| static | reader | 200 | 72.3 ± 1.1 | 73 | 0% | 0% | 9.6 | 0.63 | cultivate (81%) | no |
| static | best_response | 200 | 102.6 ± 1.4 | 104 | 0% | 4% | 15.6 | 0.46 | cultivate (66%) | yes |

| Mode | Lower | Upper | Δ mean days | Mann-Whitney p |
| --- | --- | --- | --- | --- |
| on | idle | random | +7.8 | 1.63e-74 |
| on | random | spammer | +11.6 | 5.18e-31 |
| on | spammer | turtle | +2.9 | 3.71e-05 |
| on | turtle | drainer | -22.2 | 7.65e-68 |
| on | drainer | rotator | +33.4 | 7.31e-72 |
| on | rotator | reader | -1.3 | 0.0542 |
| on | reader | best_response | +38.7 | 2.37e-64 |
| static | idle | random | +9.2 | 8.5e-72 |
| static | random | spammer | +11.9 | 1.55e-29 |
| static | spammer | turtle | +21.7 | 1.67e-50 |
| static | turtle | drainer | -42.8 | 4.55e-76 |
| static | drainer | rotator | +64.9 | 1.39e-76 |
| static | rotator | reader | -6.7 | 1.3e-17 |
| static | reader | best_response | +30.3 | 1.52e-64 |

| Bot | Static brains (days) | Learning brains (days) | Change | p |
| --- | --- | --- | --- | --- |
| idle | 14.0 | 14.0 | -0.2% | 0.0571 |
| random | 23.2 | 21.8 | -6.3% | 0.149 |
| spammer | 35.1 | 33.3 | -5.2% | 0.149 |
| turtle | 56.8 | 36.2 | -36.3% | 3.16e-55 |
| drainer | 14.0 | 14.0 | 0.0% | 1 |
| rotator | 78.9 | 47.4 | -39.9% | 1.2e-56 |
| reader | 72.3 | 46.1 | -36.2% | 2e-62 |
| best_response | 102.6 | 84.9 | -17.3% | 3.65e-31 |

| Mode | Bot | n | Mean days ±95% | Median | Lost by 30 | Reached cap | Crises | Adaptation index | Top op (share) | In band |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| on | greedy | 60 | 61.3 ± 3.5 | 63 | 2% | 0% | 7.5 | 0.51 | cultivate (51%) | yes |
| static | greedy | 60 | 83.0 ± 2.9 | 85 | 0% | 0% | 11.5 | 0.32 | cultivate (50%) | no |

| Bot | Static brains (days) | Learning brains (days) | Change | p |
| --- | --- | --- | --- | --- |
| greedy | 83.0 | 61.3 | -26.1% | 1.8e-13 |

| Mode | Bot | n | Mean days ±95% | Median | Lost by 30 | Reached cap | Crises | Adaptation index | Top op (share) | In band |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| on | planner | 30 | 65.6 ± 5.5 | 66 | 0% | 0% | 8.4 | 0.51 | cultivate (52%) | no |
| on | montecarlo | 30 | 73.5 ± 4.3 | 76 | 0% | 0% | 9.8 | 0.49 | cultivate (50%) | no |
| static | planner | 30 | 87.1 ± 2.9 | 87 | 0% | 0% | 12.4 | 0.29 | cultivate (54%) | yes |
| static | montecarlo | 30 | 93.8 ± 3.4 | 94 | 0% | 0% | 13.7 | 0.33 | cultivate (52%) | yes |

| Mode | Lower | Upper | Δ mean days | Mann-Whitney p |
| --- | --- | --- | --- | --- |
| on | planner | montecarlo | +8.0 | 0.027 |
| static | planner | montecarlo | +6.7 | 0.00693 |

| Bot | Static brains (days) | Learning brains (days) | Change | p |
| --- | --- | --- | --- | --- |
| planner | 87.1 | 65.6 | -24.7% | 4.05e-07 |
| montecarlo | 93.8 | 73.5 | -21.6% | 1.73e-08 |


## Financier (added after the cash-play investigation; same seeds)

| Mode | Bot | n | Mean days ±95% | Median | Lost by 30 | Reached cap | Crises | Adaptation index | Top op (share) | In band |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| on | financier | 200 | 34.6 ± 2.9 | 26 | 59% | 0% | 2.8 | 0.78 | cultivate (68%) | yes |
| static | financier | 200 | 80.4 ± 1.5 | 81 | 0% | 0% | 9.4 | 0.31 | cultivate (68%) | no |

| Bot | Static brains (days) | Learning brains (days) | Change | p |
| --- | --- | --- | --- | --- |
| financier | 80.4 | 34.6 | -57.0% | 1.64e-55 |
