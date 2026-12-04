# Changelog

Format : une section par version, la plus récente en haut.

## [0.1.0] — Phase 1 : fondations
- Pipeline Iris complet pour Overworld, Nether et End (`world0`, `world-1`, `world1`), programmes générés par `tools/gen_programs.py`.
- G-buffer compact (albédo, matériau, lightmap, AO, normales, PBR) et éclairage différé en HDR linéaire.
- Ciel physique (Rayleigh, Mie, ozone) calculé une fois par frame dans une LUT 256×128, irradiance du ciel en harmoniques sphériques.
- Soleil avec assombrissement du limbe, lune avec phases, étoiles colorées qui scintillent.
- Brouillard atmosphérique en hauteur et brouillard de bord de rendu.
- Tonemap AgX (3 looks) ou ACES, balance des blancs, saturation, contraste, vignette, dithering.
- Menu d'options FR/EN, 4 profils (Performance, Moyen, Haute, Ultra), `block.properties` avec les blocs 26.x.
- Outils : `tools/validate.py` (compilation glslang par profil + liaison OpenGL optionnelle), `tools/package.py`, banc de prévisualisation hors-jeu `tools/preview/`.
