---
name: shader-qa
description: Validation et tests de Solstice — script de vérification GLSL, packaging en zip, checklist de test en jeu et format du rapport de fin de phase. À suivre avant chaque commit et à la fin de chaque phase.
---

# Qualité et tests de Solstice

## Ce que l'environnement de dev peut et ne peut pas faire
- **Peut** : vérifier que le GLSL compile, que les includes et options sont cohérents, que le zip est bien formé.
- **Ne peut pas** : lancer Minecraft ni voir le rendu. Le jugement visuel et les FPS viennent du joueur. Ne jamais prétendre qu'un effet « rend bien » sans retour du joueur.

## tools/validate.py (à créer en phase 1)
1. Installer `glslang-tools` (fournit `glslangValidator`) si absent.
2. Pour chaque .vsh/.fsh de chaque dossier de dimension : résoudre récursivement les `#include "/..."` (chemins relatifs à `shaders/`), détecter les includes circulaires.
3. Compiler pour **chaque profil** (Performance, Moyen, Haute, Ultra) en injectant les `#define` du profil, plus les macros que fournit Iris (`MC_VERSION`, `IS_IRIS`, etc.). Stub des uniforms et samplers que le loader fournit si nécessaire.
4. Vérifier : chaque option de `settings.glsl` est présente dans le menu de `shaders.properties` et dans les deux fichiers de langue ; chaque colortex utilisé est documenté dans `buffers.glsl`.
5. Code de sortie non nul à la moindre erreur, avec le fichier et la ligne.

## Packaging
`tools/package.py` crée `dist/Solstice-26.2-IRIS.zip` (code sans commentaires) avec `shaders/`, `LICENSE`, `CREDITS.md` à la racine du zip (format attendu par Iris : `shaderpacks/Solstice-x.zip/shaders/...`).

## Rapport de fin de phase (à envoyer au joueur, en français, court)
1. Ce qui a été ajouté, en 3 à 5 puces.
2. Où télécharger le zip et comment l'installer (le glisser dans `.minecraft/shaderpacks`, ne pas le dézipper).
3. **Scène de test précise** à reproduire. Exemples : forêt de chênes noirs à 7h du matin (`/time set 1000`) face au soleil pour les godrays ; grotte avec torches, lanternes et feu des âmes pour les lumières ; lac par temps de pluie (`/weather rain`) pour l'eau ; Nether dans un bastion ; île principale de l'End.
4. Ce qu'on attend en retour : capture(s) d'écran + FPS en preset Haute et Ultra à cet endroit.
5. Problèmes connus.
Puis **s'arrêter** et attendre le retour.

## Bugs classiques à vérifier avant de livrer
- Ghosting de la TAA sur les objets en mouvement.
- Acné ou peter-panning des ombres.
- Rayons qui traversent les murs (godrays) ou fuites de lumière en grotte.
- Eau visible à travers les blocs, bord de l'eau mal géré.
- NaN/Inf qui créent des pixels noirs ou blancs (bloom qui explose) : protéger les divisions et les `pow`.
- Rendu correct sous l'eau, dans la lave et dans la neige poudreuse (`isEyeInWater` 1, 2, 3).
