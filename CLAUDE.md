# Solstice Shaders — règles du projet

Shader pack réaliste pour Minecraft Java **26.2**, chargé par **Iris 1.11+** (Sodium requis). Rendu **OpenGL** : Iris ne supporte pas Vulkan sur 26.2.
Inspiré de Photon, Complementary Unbound et Chocapic13, mais écrit par nous.

## Cible matérielle
- Le pack est destiné à être publié : aucun réglage n'est calé sur une carte graphique précise.
- Les quatre presets couvrent une gamme de machines, du GPU modeste (Performance) au haut de gamme (Ultra, path tracing). Voir skill `gpu-budget`.

## Skills à utiliser
- `iris-pipeline` : structure du pack, passes, buffers, dimensions, options. **À lire avant de créer ou déplacer un fichier .fsh/.vsh.**
- `realistic-lighting` : ciel, soleil, ombres, godrays, lumières colorées, eau, nuages, post-process.
- `gpu-budget` : règles de performance et presets. **À lire avant d'ajouter un effet coûteux.**
- `shader-qa` : validation GLSL, checklist de test, rapport de phase. **À suivre avant chaque commit.**
- `credits-licences` : ce qu'on a le droit de reprendre. **À lire avant de s'inspirer du code d'un autre pack.**

## Règles de travail
1. Une phase à la fois (voir PROMPT.md). À la fin de chaque phase : valider, committer, écrire le rapport, puis **s'arrêter** pour attendre les captures et les FPS du joueur.
2. Ne jamais casser une phase validée : toute nouvelle fonctionnalité passe derrière une option `#define` dans le menu.
3. Lancer `python3 tools/validate.py` avant chaque commit. Aucun commit si la validation échoue.
4. Tenir à jour `CHANGELOG.md` et `CREDITS.md`.
5. Commentaires du code en anglais, rapports au joueur en français, courts et concrets.
6. Ne pas inventer d'uniforms ou de directives Iris : en cas de doute, vérifier dans la doc (shaders.properties / ShaderDoc d'Iris) ou se limiter aux fonctionnalités OptiFine standard.
