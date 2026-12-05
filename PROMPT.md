# Prompt de lancement — Solstice Shaders

Copie tout ce qui suit dans une session Claude Code ouverte sur ce dépôt.

---

Tu vas développer **Solstice**, un shader pack réaliste pour Minecraft Java 26.2, chargé par Iris 1.11+ (OpenGL, pas de Vulkan). Le but : un rendu au niveau de Photon et Complementary Unbound, avec les meilleures idées de chacun, mais plus optimisé, et écrit par nous.

Avant tout, lis `CLAUDE.md` et les 5 skills dans `.claude/skills/` (iris-pipeline, realistic-lighting, gpu-budget, shader-qa, credits-licences). Ils font autorité : en cas de doute, suis-les.

## Ce que le joueur veut absolument
1. **Réalisme** : atmosphère physique, couchers de soleil naturels, ombres douces, eau crédible, nuages volumétriques.
2. **Performance** : 4 presets (Performance, Moyen, Haute, Ultra) couvrant une gamme de machines, du GPU modeste au haut de gamme (le pack sera publié : pas de réglage calé sur une carte précise).
3. **Godrays à travers les feuilles** : de vrais rayons volumétriques découpés par le feuillage, surtout le matin en forêt.
4. **Lumières réalistes (« IRL lights »)** : chaque source avec sa vraie température de couleur, atténuation physique, flammes qui scintillent, lumières colorées qui se mélangent, adaptation de l'œil en entrant dans une grotte, transitions douces jour/nuit/météo.
5. **Les trois dimensions** : Overworld, Nether et End, chacune avec son ambiance propre.
6. Un menu d'options clair, en français et en anglais.

## Plan en phases
Fais **une phase à la fois**. À la fin de chaque phase : `tools/validate.py` sans erreur, zip généré dans `dist/`, commit, rapport au joueur (format du skill `shader-qa`), puis **arrête-toi** et attends ses captures et ses FPS avant de continuer.

- **Phase 1 — Fondations.** Arborescence, `settings.glsl`, `buffers.glsl`, `shaders.properties` avec menu et 4 profils vides, `dimension.properties`, dossiers world0/world-1/world1, `tools/validate.py`, `tools/package.py`, `CREDITS.md`, `CHANGELOG.md`. Rendu minimal mais propre : HDR linéaire, tonemap, ciel atmosphérique avec LUT, soleil et lune.
- **Phase 2 — Ombres et lumière du soleil.** Carte d'ombres distordue, PCSS, ombres colorées, SSS des feuilles, BRDF GGX, support LabPBR, AO.
- **Phase 3 — Godrays et brouillard volumétrique.** Raymarching dans l'espace des ombres avec les feuilles en alpha-test, demi-résolution + accumulation temporelle, TAA.
- **Phase 4 — Lumières réalistes.** Table des émetteurs en Kelvin, atténuation physique, scintillement, floodfill coloré (Haute+), lumière en main, exposition automatique.
- **Phase 5 — Eau et reflets.** Vagues, réfraction, absorption, caustiques, SSR, surfaces mouillées sous la pluie.
- **Phase 6 — Ciel vivant.** Nuages volumétriques + cirrus, météo et orages, étoiles, phases de lune.
- **Phase 7 — Nether et End.** Ambiances dédiées (voir skill iris-pipeline).
- **Phase 8 — Finitions.** Bloom, étalonnage, calibrage final des presets d'après les FPS du joueur, traductions, nettoyage, version 1.0.

## Contraintes
- Licences : Photon (MIT) peut être adapté avec crédit. Complementary et Chocapic13 : inspiration uniquement, **zéro copier-coller** (voir skill credits-licences).
- N'invente pas d'uniforms ni de propriétés Iris. Si tu as accès au web, vérifie dans la doc Iris (ShaderDoc, shaders.properties) ; sinon, reste sur ce qui est standard.
- Tu ne peux pas voir le jeu : ne dis jamais qu'un effet « rend bien » avant le retour du joueur. Dis ce que tu as implémenté et ce qu'il faut regarder.
- Si une phase fait passer le preset Haute sous sa cible de FPS, optimise avant d'avancer.
- Rapports en français, courts : le joueur lit sur téléphone.

Commence par la phase 1.
