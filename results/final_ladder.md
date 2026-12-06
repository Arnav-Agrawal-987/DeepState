# Final ladder with the covert layer (held-out seeds from 710000; 120-day cap)

Cheap bots, reader, best response and operative: 200 seeds. Greedy: 60. Planner and Monte Carlo: 30 (learning brains only).

| Mode | Bot | n | Mean days ±95% | Median | Lost by 30 | Reached cap | Crises | Adaptation index | Top op (share) | In band |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| on | idle | 200 | 15.0 ± 0.0 | 15 | 100% | 0% | 0.0 | – | None (0%) | yes |
| on | random | 200 | 16.6 ± 0.7 | 16 | 98% | 0% | 0.1 | 0.50 | cultivate (22%) | yes |
| on | spammer | 200 | 38.8 ± 1.9 | 41 | 36% | 0% | 3.6 | 0.03 | cultivate (94%) | yes |
| on | turtle | 200 | 34.9 ± 1.6 | 37 | 40% | 0% | 2.7 | 1.38 | lay_low (62%) | yes |
| on | drainer | 200 | 14.9 ± 0.0 | 15 | 100% | 0% | 0.0 | 0.12 | fundraise (66%) | no |
| on | financier | 200 | 24.1 ± 2.0 | 21 | 80% | 0% | 1.3 | 1.03 | cultivate (69%) | no |
| on | rotator | 200 | 44.9 ± 2.2 | 42 | 24% | 0% | 4.7 | 0.62 | cultivate (89%) | yes |
| on | reader | 200 | 41.2 ± 1.4 | 42 | 20% | 0% | 3.9 | 0.82 | cultivate (79%) | no |
| on | best_response | 200 | 86.0 ± 1.7 | 86 | 0% | 0% | 11.7 | 0.86 | cultivate (62%) | no |
| on | operative | 200 | 73.7 ± 3.3 | 73 | 4% | 2% | 9.8 | 2.49 | cultivate (26%) | yes |
| static | idle | 200 | 15.0 ± 0.0 | 15 | 100% | 0% | 0.0 | – | None (0%) | yes |
| static | random | 200 | 17.8 ± 0.9 | 17 | 96% | 0% | 0.2 | 0.16 | fundraise (21%) | yes |
| static | spammer | 200 | 40.3 ± 1.8 | 37 | 30% | 0% | 3.8 | 0.13 | cultivate (94%) | yes |
| static | turtle | 200 | 57.5 ± 0.8 | 58 | 0% | 0% | 6.1 | 0.62 | lay_low (66%) | no |
| static | drainer | 200 | 14.9 ± 0.0 | 15 | 100% | 0% | 0.0 | 0.03 | fundraise (66%) | no |
| static | financier | 200 | 75.6 ± 1.2 | 76 | 0% | 0% | 8.5 | 0.29 | cultivate (67%) | no |
| static | rotator | 200 | 78.9 ± 0.9 | 79 | 0% | 0% | 10.9 | 0.32 | cultivate (85%) | no |
| static | reader | 200 | 72.4 ± 1.1 | 74 | 0% | 0% | 9.4 | 0.49 | cultivate (77%) | no |
| static | best_response | 200 | 103.0 ± 1.2 | 103 | 0% | 2% | 15.1 | 0.43 | cultivate (64%) | yes |
| static | operative | 200 | 117.4 ± 1.2 | 120 | 0% | 86% | 17.7 | 1.94 | person:handle (19%) | yes |

| Mode | Lower | Upper | Δ mean days | Mann-Whitney p |
| --- | --- | --- | --- | --- |
| on | idle | random | +1.6 | 5.87e-05 |
| on | random | spammer | +22.2 | 1.91e-56 |
| on | spammer | turtle | -3.9 | 0.0864 |
| on | turtle | drainer | -20.0 | 2.16e-57 |
| on | drainer | financier | +9.2 | 0.00151 |
| on | financier | rotator | +20.8 | 2.13e-32 |
| on | rotator | reader | -3.8 | 0.0213 |
| on | reader | best_response | +44.8 | 2.18e-66 |
| on | best_response | operative | -12.3 | 2.29e-09 |
| static | idle | random | +2.8 | 1.2e-08 |
| static | random | spammer | +22.5 | 8.22e-55 |
| static | spammer | turtle | +17.2 | 2.8e-38 |
| static | turtle | drainer | -42.5 | 1.43e-74 |
| static | drainer | financier | +60.7 | 1.75e-74 |
| static | financier | rotator | +3.2 | 8.25e-06 |
| static | rotator | reader | -6.4 | 3.6e-15 |
| static | reader | best_response | +30.6 | 9.01e-67 |
| static | best_response | operative | +14.4 | 8.63e-53 |

| Bot | Static brains (days) | Learning brains (days) | Change | p |
| --- | --- | --- | --- | --- |
| idle | 15.0 | 15.0 | 0.0% | 1 |
| random | 17.8 | 16.6 | -6.8% | 0.0741 |
| spammer | 40.3 | 38.8 | -3.7% | 0.148 |
| turtle | 57.5 | 34.9 | -39.3% | 5.91e-58 |
| drainer | 14.9 | 14.9 | -0.2% | 0.351 |
| financier | 75.6 | 24.1 | -68.1% | 6.9e-65 |
| rotator | 78.9 | 44.9 | -43.0% | 9.75e-62 |
| reader | 72.4 | 41.2 | -43.2% | 5.29e-65 |
| best_response | 103.0 | 86.0 | -16.5% | 1.71e-37 |
| operative | 117.4 | 73.7 | -37.2% | 2.59e-63 |

| Mode | Bot | n | Mean days ±95% | Median | Lost by 30 | Reached cap | Crises | Adaptation index | Top op (share) | In band |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| on | greedy | 60 | 64.3 ± 3.1 | 67 | 0% | 0% | 7.7 | 0.51 | cultivate (50%) | yes |
| static | greedy | 60 | 82.8 ± 2.3 | 82 | 0% | 0% | 11.0 | 0.35 | cultivate (49%) | no |

| Bot | Static brains (days) | Learning brains (days) | Change | p |
| --- | --- | --- | --- | --- |
| greedy | 82.8 | 64.3 | -22.3% | 3.6e-13 |

| Mode | Bot | n | Mean days ±95% | Median | Lost by 30 | Reached cap | Crises | Adaptation index | Top op (share) | In band |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| on | planner | 30 | 69.4 ± 5.7 | 70 | 0% | 0% | 8.6 | 0.54 | cultivate (53%) | no |
| on | montecarlo | 30 | 77.9 ± 3.8 | 78 | 0% | 0% | 10.0 | 0.51 | cultivate (49%) | no |

| Mode | Lower | Upper | Δ mean days | Mann-Whitney p |
| --- | --- | --- | --- | --- |
| on | planner | montecarlo | +8.5 | 0.0296 |

