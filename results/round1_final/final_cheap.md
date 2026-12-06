| Mode | Bot | n | Mean days ±95% | Median | Lost by 30 | Reached cap | Crises | Adaptation index | Top op (share) | In band |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| on | idle | 200 | 15.0 ± 0.0 | 15 | 100% | 0% | 0.0 | – | None (0%) | yes |
| on | random | 200 | 22.0 ± 0.8 | 21 | 92% | 0% | 0.1 | 0.30 | cultivate (30%) | yes |
| on | spammer | 200 | 31.8 ± 1.5 | 29 | 66% | 0% | 2.5 | -0.00 | cultivate (98%) | yes |
| on | turtle | 200 | 24.0 ± 1.0 | 22 | 86% | 0% | 1.3 | 0.93 | lay_low (57%) | no |
| on | drainer | 200 | 15.0 ± 0.0 | 15 | 100% | 0% | 0.0 | 0.15 | fundraise (66%) | no |
| on | rotator | 200 | 41.6 ± 2.2 | 42 | 38% | 0% | 4.1 | 0.51 | cultivate (97%) | yes |
| on | reader | 200 | 36.9 ± 1.2 | 36 | 32% | 0% | 3.3 | 0.68 | cultivate (88%) | no |
| on | best_response | 200 | 53.9 ± 1.2 | 55 | 0% | 0% | 6.4 | 0.27 | cultivate (79%) | no |
| static | idle | 200 | 15.0 ± 0.0 | 15 | 100% | 0% | 0.0 | – | None (0%) | yes |
| static | random | 200 | 22.9 ± 0.8 | 21 | 90% | 0% | 0.2 | 0.14 | cultivate (30%) | yes |
| static | spammer | 200 | 35.4 ± 1.7 | 36 | 50% | 0% | 3.0 | 0.17 | cultivate (97%) | yes |
| static | turtle | 200 | 46.5 ± 0.9 | 49 | 2% | 0% | 4.6 | 0.41 | lay_low (57%) | yes |
| static | drainer | 200 | 15.0 ± 0.0 | 15 | 100% | 0% | 0.0 | 0.04 | fundraise (66%) | no |
| static | rotator | 200 | 75.0 ± 0.9 | 75 | 0% | 0% | 10.1 | 0.29 | cultivate (94%) | no |
| static | reader | 200 | 60.1 ± 1.0 | 60 | 0% | 0% | 7.3 | 0.39 | cultivate (90%) | no |
| static | best_response | 200 | 71.2 ± 1.0 | 72 | 0% | 0% | 9.6 | 0.26 | cultivate (79%) | no |

| Mode | Lower | Upper | Δ mean days | Mann-Whitney p |
| --- | --- | --- | --- | --- |
| on | idle | random | +7.0 | 3.03e-73 |
| on | random | spammer | +9.8 | 2.96e-28 |
| on | spammer | turtle | -7.8 | 7.28e-16 |
| on | turtle | drainer | -9.0 | 7.91e-28 |
| on | drainer | rotator | +26.6 | 2.38e-61 |
| on | rotator | reader | -4.7 | 0.00176 |
| on | reader | best_response | +16.9 | 1.75e-45 |
| static | idle | random | +7.9 | 4.19e-74 |
| static | random | spammer | +12.5 | 1.52e-26 |
| static | spammer | turtle | +11.2 | 1.64e-21 |
| static | turtle | drainer | -31.5 | 3.74e-75 |
| static | drainer | rotator | +60.0 | 2.85e-76 |
| static | rotator | reader | -14.9 | 3.09e-55 |
| static | reader | best_response | +11.1 | 6.69e-36 |

| Bot | Static brains (days) | Learning brains (days) | Change | p |
| --- | --- | --- | --- | --- |
| idle | 15.0 | 15.0 | 0.0% | 1 |
| random | 22.9 | 22.0 | -3.8% | 0.0194 |
| spammer | 35.4 | 31.8 | -10.2% | 0.000747 |
| turtle | 46.5 | 24.0 | -48.5% | 1.8e-63 |
| drainer | 15.0 | 15.0 | -0.1% | 0.412 |
| rotator | 75.0 | 41.6 | -44.5% | 7.86e-62 |
| reader | 60.1 | 36.9 | -38.5% | 7.89e-63 |
| best_response | 71.2 | 53.9 | -24.3% | 2.29e-53 |
