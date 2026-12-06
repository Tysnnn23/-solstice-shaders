---
name: gpu-budget
description: Règles de performance et contenu des presets de Solstice (Performance, Moyen, Haute, Ultra), pour une gamme de GPU (le pack est destiné à être publié). À utiliser avant d'ajouter un effet coûteux, en optimisant, ou en modifiant les profils.
---

# Budget GPU de Solstice

## À qui s'adresse chaque preset
Le pack sera publié : aucun preset n'est calé sur une carte graphique précise, et aucun chiffre de FPS n'est annoncé sans mesure en jeu.
- Performance : GPU modestes ou intégrés. Rien de coûteux, tout ce qui est facultatif est coupé.
- Moyen : cartes d'entrée de gamme récentes.
- Haute : cartes de milieu de gamme. C'est le rendu de référence du pack.
- Ultra : haut de gamme (path tracing, reflets tracés).
Un nouvel effet coûteux est coupé dans Performance, et son coût est borné (distance, nombre de pas, demi-résolution) pour les autres. Si une phase alourdit nettement Haute, on optimise avant de passer à la suite.

## Règles d'optimisation
1. **Demi-résolution + temporel** pour tout ce qui est flou par nature : godrays/brouillard volumétrique, nuages, AO, SSR rugueuses. Upscale bilatéral guidé par la profondeur.
2. **Accumulation temporelle** plutôt que plus d'échantillons par frame. Jitter avec du bruit bleu ou IGN.
3. **LUT** pour l'atmosphère : pas de diffusion complète par pixel.
4. **Early-out** : sortir tôt pour le ciel (profondeur = 1), sous terre (lightmap ciel ≈ 0 → pas de godrays ni de nuages), et dans les zones entièrement à l'ombre.
5. Couper les programmes inutiles via `program.X.enabled` plutôt que des branches dynamiques dans le shader.
6. Formats compacts : R11G11B10F ou RGBA16F pour le HDR, normales encodées en octaèdre sur 2 canaux. Pas de RGBA32F sans justification écrite.
7. Limiter les lectures de texture dans les boucles de raymarching ; précalculer ce qui peut l'être.
8. Résolution de la carte d'ombres et distance d'ombre réglées par preset.

## Contenu des presets
| Effet | Performance | Moyen | Haute | Ultra |
|---|---|---|---|---|
| Carte d'ombres | 1024, PCF simple | 2048, PCF | 2048, PCSS | 4096, PCSS |
| Godrays volumétriques | off (godrays écran légers) | 8 pas, 1/2 rés | 12 pas, 1/2 rés | 20 pas, 1/2 rés |
| Lumières colorées floodfill | off (lightmap teintée) | off | on | on, portée max |
| Nuages volumétriques | 2D seulement | 1/4 rés | 1/2 rés | 1/2 rés, plus de pas |
| AO | off | SSAO | GTAO | GTAO + plus d'échantillons |
| SSR | off (ciel seul) | eau seule | eau + métaux | toutes surfaces |
| TAA | on | on | on | on |
| Bloom | léger | on | on | on + flare |

## Mesure
Le profilage GPU n'est pas possible depuis l'environnement de dev : la mesure vient du joueur (FPS affichés par F3, même endroit, même heure en jeu). Le rapport de phase (skill `shader-qa`) doit dire précisément où et comment mesurer.
