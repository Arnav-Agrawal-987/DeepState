| Mode | Bot | n | Mean days ±95% | Median | Lost by 30 | Reached cap | Crises | Adaptation index | Top op (share) | In band |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| on | drainer | 200 | 15.0 ± 0.0 | 15 | 100% | 0% | 0.0 | 0.15 | fundraise (66%) | no |
| on | idle | 200 | 15.0 ± 0.0 | 15 | 100% | 0% | 0.0 | – | None (0%) | yes |
| on | random | 200 | 22.0 ± 0.8 | 21 | 92% | 0% | 0.1 | 0.30 | cultivate (30%) | yes |
| on | turtle | 200 | 24.0 ± 1.0 | 22 | 86% | 0% | 1.3 | 0.93 | lay_low (57%) | no |
| on | spammer | 200 | 31.8 ± 1.5 | 29 | 66% | 0% | 2.5 | -0.00 | cultivate (98%) | yes |
| on | reader | 200 | 36.9 ± 1.2 | 36 | 32% | 0% | 3.3 | 0.68 | cultivate (88%) | no |
| on | rotator | 200 | 41.6 ± 2.2 | 42 | 38% | 0% | 4.1 | 0.51 | cultivate (97%) | yes |
| on | best_response | 200 | 53.9 ± 1.2 | 55 | 0% | 0% | 6.4 | 0.27 | cultivate (79%) | no |
| on | greedy | 60 | 54.0 ± 3.4 | 56 | 7% | 0% | 5.9 | 0.50 | cultivate (52%) | yes |
| on | planner | 30 | 55.1 ± 5.4 | 56 | 3% | 0% | 6.1 | 0.57 | cultivate (54%) | no |
| on | montecarlo | 30 | 58.6 ± 4.1 | 58 | 0% | 0% | 6.8 | 0.49 | cultivate (58%) | no |
| static | drainer | 200 | 15.0 ± 0.0 | 15 | 100% | 0% | 0.0 | 0.04 | fundraise (66%) | no |
| static | idle | 200 | 15.0 ± 0.0 | 15 | 100% | 0% | 0.0 | – | None (0%) | yes |
| static | random | 200 | 22.9 ± 0.8 | 21 | 90% | 0% | 0.2 | 0.14 | cultivate (30%) | yes |
| static | turtle | 200 | 46.5 ± 0.9 | 49 | 2% | 0% | 4.6 | 0.41 | lay_low (57%) | yes |
| static | spammer | 200 | 35.4 ± 1.7 | 36 | 50% | 0% | 3.0 | 0.17 | cultivate (97%) | yes |
| static | reader | 200 | 60.1 ± 1.0 | 60 | 0% | 0% | 7.3 | 0.39 | cultivate (90%) | no |
| static | rotator | 200 | 75.0 ± 0.9 | 75 | 0% | 0% | 10.1 | 0.29 | cultivate (94%) | no |
| static | best_response | 200 | 71.2 ± 1.0 | 72 | 0% | 0% | 9.6 | 0.26 | cultivate (79%) | no |
| static | greedy | 60 | 73.7 ± 2.0 | 75 | 0% | 0% | 9.2 | 0.34 | cultivate (52%) | yes |
| static | planner | 30 | 77.9 ± 2.9 | 79 | 0% | 0% | 10.2 | 0.39 | cultivate (55%) | yes |
| static | montecarlo | 30 | 77.7 ± 2.8 | 77 | 0% | 0% | 10.3 | 0.32 | cultivate (58%) | no |

| Mode | Lower | Upper | Δ mean days | Mann-Whitney p |
| --- | --- | --- | --- | --- |
| on | drainer | idle | +0.0 | 0.045 |
| on | idle | random | +7.0 | 3.03e-73 |
| on | random | turtle | +2.0 | 0.000316 |
| on | turtle | spammer | +7.8 | 7.28e-16 |
| on | spammer | reader | +5.2 | 2.87e-07 |
| on | reader | rotator | +4.7 | 0.00176 |
| on | rotator | best_response | +12.3 | 1.23e-14 |
| on | best_response | greedy | +0.1 | 0.588 |
| on | greedy | planner | +1.1 | 0.84 |
| on | planner | montecarlo | +3.5 | 0.351 |
| static | drainer | idle | +0.0 | 0.158 |
| static | idle | random | +7.9 | 4.19e-74 |
| static | random | turtle | +23.7 | 3.02e-64 |
| static | turtle | spammer | -11.2 | 1.64e-21 |
| static | spammer | reader | +24.7 | 9.42e-54 |
| static | reader | rotator | +14.9 | 3.09e-55 |
| static | rotator | best_response | -3.8 | 3.44e-11 |
| static | best_response | greedy | +2.6 | 0.0258 |
| static | greedy | planner | +4.1 | 0.0146 |
| static | planner | montecarlo | -0.2 | 0.836 |

| Bot | Static brains (days) | Learning brains (days) | Change | p |
| --- | --- | --- | --- | --- |
| drainer | 15.0 | 15.0 | -0.1% | 0.412 |
| idle | 15.0 | 15.0 | 0.0% | 1 |
| random | 22.9 | 22.0 | -3.8% | 0.0194 |
| turtle | 46.5 | 24.0 | -48.5% | 1.8e-63 |
| spammer | 35.4 | 31.8 | -10.2% | 0.000747 |
| reader | 60.1 | 36.9 | -38.5% | 7.89e-63 |
| rotator | 75.0 | 41.6 | -44.5% | 7.86e-62 |
| best_response | 71.2 | 53.9 | -24.3% | 2.29e-53 |
| greedy | 73.7 | 54.0 | -26.7% | 1.06e-14 |
| planner | 77.9 | 55.1 | -29.2% | 7.59e-08 |
| montecarlo | 77.7 | 58.6 | -24.5% | 2.61e-08 |
