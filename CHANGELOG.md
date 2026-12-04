# Changelog

Format : une section par version, la plus récente en haut.

## [0.2.0] — Phase 2 : ombres et lumière du soleil
- Carte d'ombres distordue (résolution concentrée autour du joueur, profondeur étendue ×5 pour les reliefs lointains).
- Ombres douces PCSS (nettes au contact, floues au loin) ou PCF, filtrage matériel quand Iris le permet.
- Ombres colorées à travers vitraux et verre teinté ; absorption de l'eau selon la profondeur.
- Diffusion sous-surface des feuilles, de l'herbe et de la neige (contre-jour), épaisseur lue dans la carte d'ombres.
- Occlusion ambiante GTAO en demi-résolution avec suréchantillonnage guidé par la profondeur, multi-rebond.
- Ciel sous l'horizon remplacé par la brume (plus de bande brune au bord du rendu), effet Purkinje la nuit.
- Lumière des blocs plus proche de l'inverse du carré.
- Profils : ombres 1024/2048/2048/4096, distance 96/128/160/224, AO off/rapide/GTAO/GTAO haute.

## [0.1.0] — Phase 1 : fondations
- Pipeline Iris complet pour Overworld, Nether et End (`world0`, `world-1`, `world1`), programmes générés par `tools/gen_programs.py`.
- G-buffer compact (albédo, matériau, lightmap, AO, normales, PBR) et éclairage différé en HDR linéaire.
- Ciel physique (Rayleigh, Mie, ozone) calculé une fois par frame dans une LUT 256×128, irradiance du ciel en harmoniques sphériques.
- Soleil avec assombrissement du limbe, lune avec phases, étoiles colorées qui scintillent.
- Brouillard atmosphérique en hauteur et brouillard de bord de rendu.
- Tonemap AgX (3 looks) ou ACES, balance des blancs, saturation, contraste, vignette, dithering.
- Menu d'options FR/EN, 4 profils (Performance, Moyen, Haute, Ultra), `block.properties` avec les blocs 26.x.
- Outils : `tools/validate.py` (compilation glslang par profil + liaison OpenGL optionnelle), `tools/package.py`, banc de prévisualisation hors-jeu `tools/preview/`.
