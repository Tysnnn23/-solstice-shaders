---
name: iris-pipeline
description: Structure d'un shader pack Iris/OptiFine pour Solstice (programmes, passes, buffers, dimensions Nether/End, menu d'options, profils). À utiliser avant de créer, renommer ou réorganiser des fichiers de shader ou shaders.properties.
---

# Pipeline Iris de Solstice

## Arborescence
```
shaders/
  shaders.properties      # options, profils, buffers, custom uniforms, images
  dimension.properties    # mappe les dimensions (vanilla + moddées) vers les dossiers
  lang/en_US.lang (anglais, repli pour toutes les langues), fr_FR.lang (+ fr_CA/fr_CH copiés par tools/sync_lang.py)
  lib/                    # code partagé, inclus avec #include "/lib/..."
    settings.glsl         # TOUS les #define d'options, un seul endroit
    common/  atmosphere/  lighting/  shadows/  water/  clouds/  post/
  world0/                 # Overworld
  world-1/                # Nether
  world1/                 # End
tools/validate.py
CHANGELOG.md  CREDITS.md  LICENSE
```
Chaque dossier de dimension contient des fichiers fins qui définissent une macro (`#define WORLD_OVERWORLD`, `WORLD_NETHER`, `WORLD_END`) puis incluent le programme partagé dans `/lib/programs/`. Aucune logique dupliquée entre dimensions.

Rappel : quand un dossier `worldX` existe, seul son contenu est chargé pour cette dimension, et seuls les .vsh/.fsh y sont lus. Utiliser `dimension.properties` pour que les dimensions moddées retombent sur le bon dossier (Overworld par défaut).

## Ordre des passes (Overworld)
1. `shadow` : carte d'ombres (opaque + cutout). Les feuilles doivent y être en alpha-test pour que la lumière passe entre elles (indispensable aux godrays à travers les feuilles). `shadowcolor0` stocke la couleur des translucides (vitraux, eau) pour des ombres teintées.
2. `shadowcomp` (optionnel, preset Haute+) : floodfill des lumières colorées à partir de la voxelisation des blocs lumineux d'Iris, stocké dans une custom image 3D.
3. `gbuffers_*` : écrit albedo, normales encodées, lightmap, ID de matériau, données PBR (LabPBR) dans les colortex.
4. `deferred*` : AO (GTAO/SSAO), éclairage des opaques, ciel/atmosphère dans une petite LUT.
5. `gbuffers_water` / translucides : eau, verre, glace.
6. `composite*` : réflexions (SSR), brouillard volumétrique + godrays, nuages volumétriques (demi-résolution), TAA, bloom (chaîne de downsample), exposition automatique.
   Numérotation actuelle : `composite` (lumière volumétrique), `composite1` (nuages), `composite2` (passe principale : eau, verre, réflexions, pluie), `composite3`–`composite5` (DOF : préfiltre demi-résolution, gather, résolution ; désactivées sans DOF), `composite6` (TAA), `composite7` (flou de mouvement), `composite8` (bloom : tuiles, demi-résolution), `composite9` (bloom : somme des niveaux grossiers au 1/4 de résolution, lue par `final` ; halos des lampes dans le brouillard), `composite10`–`composite12` (exposition locale : statistiques au 1/8 de résolution dans `colortex13`, flou séparable, coefficients du filtre guidé ; désactivées sans LOCAL_EXPOSURE).
   `deferred1` (demi-résolution) regroupe le path tracing d'Ultra, le rebond du soleil, les ombres des lampes (`colortex12`) et la GI en espace écran (`colortex14`).
   La pluie proche passe par `gbuffers_weather` avec un geometry shader (`.gsh`, étages « vgf » dans `tools/gen_programs.py`).
7. `final` : tonemap, étalonnage couleur, netteté légère.

Documenter dans `lib/common/buffers.glsl` le rôle et le format de **chaque** colortex (ex. `colortex0 = RGBA16F scene HDR`). Un buffer sans entrée dans ce tableau est interdit.

## Nether (world-1)
Pas de soleil ni de carte d'ombres. Ambiance portée par : brouillard volumétrique teinté par biome (uniform `biome` / custom uniforms), lumière émissive de la lave et du feu, particules de chaleur subtiles (distorsion légère, désactivable).

## End (world1)
Ciel noir étoilé spécifique, lumière directionnelle froide et diffuse, brume violette en couches, bonus : godrays depuis le portail.

## Options et menu
- Tous les `#define` dans `lib/settings.glsl`, avec valeurs listées (`// [0 1 2]`) pour qu'Iris génère les sliders.
- Écrans organisés dans `shaders.properties` : Éclairage, Ombres, Atmosphère, Eau, Nuages, Post-process, Dimensions.
- Profils : `profile.PERFORMANCE`, `profile.MEDIUM`, `profile.HIGH`, `profile.ULTRA` (contenu défini par le skill `gpu-budget`).
- Désactiver un programme entier via `program.<nom>.enabled=<OPTION>` plutôt qu'un `if` dans le shader quand un effet est coupé.
- Traductions FR et EN pour chaque option.

## Pièges vérifiés dans le code d'Iris
- Uniforms personnalisés : `uniform.<type>.<nom> = <expression>` (avec des points). Écrit `uniform.float nom = …`, Iris écarte la ligne sans erreur et la valeur reste à 0. Le validateur le refuse.
- Iris passe les sources au préprocesseur avant de lire `RENDERTARGETS` : un programme à variantes peut en porter un par branche `#ifdef`.

## Terrain lointain (Distant Horizons, Voxy)
- Sans pack de ressources, Iris remplit `normals` d'une normale plate (127, 127, 255, 255) et `specular` de zéros (`PBRType.java`) : « pas de données PBR » = spéculaire nul **et** normale plate, pas une normale nulle.
- Terrain lointain : pas de carte d'ombres ; ses ombres viennent d'une marche en espace écran (`lodShadow`, `lib/common/lod.glsl`, option `LOD_SHADOWS`).
- Distant Horizons : programmes `dh_terrain`, `dh_water`, `dh_generic` (source `lib/programs/dh_terrain.glsl`), pas de `dh_shadow`.
- Voxy : `voxy.json`, `voxy_opaque.glsl`, `voxy_translucent.glsl` dans chaque dossier de dimension, générés par `tools/gen_programs.py` (source `lib/voxy/surface.glsl`). Pas de `#version`, pas de déclaration d'uniform, pas de commentaire dans le JSON.
- Les deux écrivent le même g-buffer que le terrain du jeu ; les passes lisent leur profondeur via `lib/common/lod.glsl`. Voxy dessine ses LOD translucides avant les passes différées, Distant Horizons après.
