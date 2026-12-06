# Changelog

Format : une section par version, la plus récente en haut.

## [1.15.0] — Eau qui coule réaliste, grottes sombres, lampes douces

### Eau qui coule (option `WATER_FLOW_STYLE`, « Liquide » par défaut ; « Classique » = 1.14 à l'identique)
- Fini les rayures blanches dures et les facettes en éclats de glace sur les cascades et les ruisseaux.
- Chutes d'eau : rideau translucide et un peu blanchi par l'air, traînées douces qui descendent, ce qui est derrière est déformé à travers.
- Eau en pente : surface lisse qui suit le courant, reflets adoucis, plus de plans clairs/sombres d'un bloc à l'autre.
- Écume douce là où le courant est fort et au pied des chutes (`WATER_FLOW_FOAM`).
- L'eau qui tombe a son propre identifiant dans `block.properties` ; l'eau calme est inchangée au pixel près.

### Grottes (option `CAVE_STYLE`, « Sombres » par défaut, réglage `CAVE_DARKNESS`)
- La cause : l'adaptation de l'œil pouvait multiplier la luminosité par 32 dans le noir. Sous terre elle est maintenant limitée (×8 par défaut), dehors rien ne change.
- Une grotte sans lumière est presque noire (on devine encore les formes), une grotte éclairée garde des flaques de lumière dans le noir.
- Plus de lumière de pièce qui fuit dans les grottes fermées ; une scène éclairée par des lampes la nuit n'est plus prise pour un clair de lune.

### Torches, lanternes, fours (style `BLOCKLIGHT_STYLE` « Doux », par défaut)
- Lumière plus douce : plus de cœur blanc brûlé près de la torche, décroissance longue et progressive.
- Couleurs jaune chaud plutôt qu'orange foncé (torche, lanterne, feu de camp, glowstone).
- Flammes et textures lumineuses moins éblouissantes, façade du four allumé qui rougeoie doucement.
- Les anciens styles restent disponibles (Avancé → Rendus classiques).

### Limites connues
- Rien n'a été vu en jeu : banc de rendu logiciel uniquement, FPS non mesurés.
- Le seuil « scène éclairée par des lampes » (nuit) est une estimation à confirmer en jeu.
- La bouche du four reste un peu pâle ; les flaques de lumière gardent la forme en losange de l'éclairage vanilla.
- De loin, une chute d'eau devient un ruban pâle assez uniforme ; pas encore de brume au pied des chutes.

Bancs : `falls`, `falls_close`, `stream`, `cavern_dark`, `cavern_torches`, `cavern_furnace`, `cave`, `lamps_room`, `lamps_night`, `cornell_lamp`, `lights_row`, `lab_cave_mouth`, `noon`, `night`.

## [1.14.1] — Zip sans commentaires : Solstice-26.2-IRIS.zip

- Le zip livré s'appelle désormais `Solstice-26.2-IRIS.zip`.
- Le code du zip ne contient plus aucun commentaire : seul reste ce qu'Iris lit (listes de valeurs des options `// [...]`, options désactivées `//#define`, déclarations des buffers).
- Le rendu est identique : le zip sans commentaires est compilé pour les 4 profils (`validate.py --stripped --gl`) et comparé au pixel près avec le code commenté sur plusieurs scènes.
- Les sources du dépôt gardent leurs commentaires pour le développement ; `tools/strip_comments.py` les retire au moment du paquet.

## [1.14.0] — Menu par catégories, anglais/français selon la langue du jeu, Nether profond, End avec planète à anneaux

### Menu
- Réglages rangés en 8 catégories avec sous-menus : Éclairage, Ombres, Ciel et atmosphère, Nuages et météo, Eau, Matériaux et surfaces, Nether et End, Caméra et post-traitement.
- Nouvel écran **Réglages rapides** (les 10 réglages qui comptent le plus) et écran **Avancé et débogage** (anciens styles « classiques », nombres d'échantillons, vue de diagnostic).
- Chaque option a un nom court et une description qui dit ce qu'elle fait et son coût (coût estimé, pas mesuré). Les valeurs des options à choix ont un nom.
- Aucun réglage ni profil n'a changé : l'image est identique au pixel près.

### Langues
- Français pour les jeux réglés en français (France, Canada, Suisse : `fr_FR`, `fr_CA`, `fr_CH`), anglais pour toutes les autres langues (dont `en_GB` et `en_US`).
- `tools/sync_lang.py` recopie le français vers les autres locales françaises ; `validate.py` vérifie que chaque option, écran et valeur a un texte dans les deux langues.

### Nether (option `NETHER_STYLE`, « Profond » par défaut ; « Classique » = 1.13 à l'identique)
- Air clair près du joueur, brume en bancs qui s'épaissit au loin et estompe les piliers par couches ; vapeur chaude au ras de l'océan de lave ; teinte selon le biome.
- Plus de bande dure à l'horizon : le fond est la brume lointaine, qui rougeoie vers la lave et s'assombrit vers le plafond.
- La lave éclaire par en dessous les plafonds et les parois proches de l'océan de lave (`NETHER_LAVA_LIGHT`).
- Surface de lave : plaques de croûte sombre qui dérivent, fissures incandescentes, couleur du rouge au jaune selon la chaleur, coulées qui descendent sur les chutes de lave.
- Étincelles qui montent de la lave (cyan dans la vallée des âmes), cendre pâle dans les deltas de basalte.
- Réglage de la profondeur de la brume : `NETHER_HAZE_DEPTH`.

### End (option `END_STYLE`, « Ciel profond » par défaut ; « Classique » = 1.13 à l'identique)
- **Planète géante à anneaux** (`END_PLANET`, taille, anneaux, couleur ocre/violette/turquoise) : bandes nuageuses, assombrissement au bord, terminateur doux, anneaux avec division de Cassini et fins anneaux, ombre des anneaux sur la planète et de la planète sur les anneaux, anneaux plus lumineux à contre-jour, petite lune. Bords anticrénelés, coût limité aux pixels de ciel autour de la planète.
- Ciel plus profond : nébuleuse en bande sinueuse avec bandes de poussière sombres, étoiles fines et stables.
- La brume de l'End s'amincit avec l'altitude : ciel net au-dessus de l'île, brume conservée sur le vide et à l'horizon.
- L'île est mieux éclairée par le ciel (dessus plus clairs, dessous plus sombres) et reçoit une faible lumière de la planète.

### Limites connues
- Rien n'a été vu en jeu : rendus du banc logiciel uniquement, FPS non mesurés.
- Menu : la longueur maximale des libellés (25 caractères) est estimée ; certains textes peuvent être coupés en jeu.
- Nether : la lave vue de près reste un peu pâle (pêche), et la lumière de la lave dépend seulement de la hauteur (elle peut déborder dans des tunnels fermés vers y 31–40).
- End : la planète et son étoile sont fixes (pas de rotation), l'étoile elle-même n'est pas dessinée.

Bancs : `nc_vista`, `nc_crimson`, `nc_warped`, `nc_soul`, `nc_basalt`, `nc_ceiling`, `nc_lava`, `nc_lights`, `nether`, `nether_soul`, `nether_glow`, `in_lava`, `end`, `end_void`, `end_flash`, `dragon_death`, `end_planet`, `end_planet_zoom`, `end_planet_void`.

## [1.13.0] — Nuit refaite, lampes, éclairs, nuages réalistes, vue sous l'eau, houle douce, reflets dansants nets
Nouveautés (toutes dans le menu ; chaque ancien rendu reste disponible avec la valeur « Classique ») :
- **Nuit refaite** (Atmosphère → **Style de nuit : Réaliste**, tous les profils) : ciel bleu marine plus clair vers l'horizon, étoiles fines de tailles variées qui scintillent, lune nette avec un halo doux et une auréole, phases de lune réelles (une nuit sans lune est vraiment sombre). Vision de nuit de l'œil : les couleurs pâlissent et bleuissent, mais le sol garde un peu de sa teinte (herbe vert pâle, sable encore chaud) ; les faces éclairées par la lune ressortent nettement des ombres. Les lampes et les fenêtres restent chaudes. Curseurs **Luminosité de la nuit**, **Luminosité de la lune**, **Contraste de la nuit**, **Bleu de la nuit**.
- **Éclairs refaits** (Nuages et météo → **Aspect des éclairs : Réaliste**) : un canal fin, éblouissant et ramifié au lieu de la colonne blanche floue ; 3 à 5 arcs successifs ; halo qui grandit avec la pluie ; le paysage s'éclaire depuis l'éclair, avec des ombres à l'opposé (Moyen et plus) ; la base des nuages s'illumine ; éclairs lointains qui clignotent à l'intérieur des nuages. La nuit, le flash éblouit sans tout blanchir. Curseurs **Luminosité de l'éclair**, **Intensité du flash** (0 = aucun flash) et option **Scintillement des éclairs** (désactivée = un seul flash doux, pour les joueurs sensibles aux flashs).
- **Nuages réalistes** (Nuages et météo → **Style des nuages : Réaliste**, Moyen, Élevé, Ultra) : types de nuages variés dans le ciel (stratocumulus plats, cumulus bourgeonnants), bases plates, sommets en chou-fleur, bords effilochés, dessous plus sombres, côté soleil chaud et ombre bleutée au coucher. La nuit, ils deviennent des formes sombres éclairées par la lune au lieu de cotons gris.
- **Vue sous l'eau** (Eau et reflets → **Vue sous l'eau : Profonde**, tous les profils) : bleu profond et saturé qui s'assombrit avec la profondeur (le rouge disparaît en premier), caustiques nettes et mouvantes au fond, rayons de lumière qui partent de la surface dans la direction du soleil réfracté, cercle de ciel au-dessus de soi (fenêtre de Snell) et reflet total des profondeurs autour. En Performance, une version légère des rayons. Curseurs **Brouillard sous l'eau** et **Force des rayons sous l'eau**. Inspiré du rendu de Derivative, d'après ses captures publiques uniquement.
- **Houle douce** (Eau et reflets → **Style des vagues : Houle douce**, tous les profils) : vagues arrondies et liquides au lieu de vaguelettes, crêtes fines et nettes au loin, reflets de la rive étirés et cassés par les vagues, scintillement du soleil en chemin de paillettes. **Relief des vagues** (Élevé, Ultra) : les crêtes cachent le creux derrière elles. La réfraction du fond reste lisible en eau peu profonde.
- **Lumière dans l'eau : Physique** (tous les profils) : vue d'en haut, l'eau profonde est sombre comme en vrai (elle renvoyait environ 14 fois trop de lumière), ce qui donne du contraste aux vagues ; l'eau peu profonde garde la couleur de son fond (turquoise sur le sable).
- **Reflets dansants nets** (Eau et reflets → **Style des reflets dansants : Net**, Élevé, Ultra) : le soleil renvoyé par l'eau dessine un réseau de fines lignes lumineuses qui bougent avec les vagues, bien visible à l'ombre (sous un pont, un ponton, un surplomb). L'ancien rendu ne variait que de ±4 % et ne se voyait pas.
- **Lampes refaites** (Éclairage → **Style des lumières : Réaliste**, tous les profils) : chaque lampe fait une flaque de lumière qui retombe vite (carré inverse près de la source, courte lumière renvoyée ensuite) au lieu d'un voile jaune uniforme ; la nuit, le sol entre deux lampes retombe au niveau du clair de lune. Vraies couleurs : torche et feu de camp orangés (~1900 K), lanterne ambrée, pierre lumineuse et lampe redstone plus chaudes que blanches, lanterne aquatique et grenoblins froids, feu des âmes cyan ; cœur plus blanc tout près de la source. Les blocs lumineux brillent comme des sources : seuls les pixels clairs de la texture s'allument (le bâton de la torche et le cadre de la lanterne restent sombres). En Élevé et Ultra, la direction de la lumière vient de la grille de voxels. Curseurs **Lumière renvoyée des lampes** et **Saturation des lampes** ; option **Sondes de distance des lampes** (flaques plus rondes, désactivée par défaut car elle peut laisser des taches sur les murs irréguliers).
- **Correction** : avec les aurores coupées et la vie ambiante activée, le pack ne compilait pas.

Limites connues : rien n'a encore été vu en jeu, seulement au banc de rendu ; le coût réel n'est pas mesuré (GPU logiciel). Au banc, les nuages réalistes coûtent environ +15 à +20 % sur la passe des nuages par beau temps et +30 à +40 % sous l'orage ; le relief des vagues environ ×2,5 sur la passe de l'eau (curseur à 0 pour le couper). Les éclairs : un seul à la fois, ombres seulement pour ce qui est à l'écran. Sous l'eau, la fenêtre de Snell est moins lumineuse que chez Derivative. Les reflets dansants ne viennent qu'en Élevé et Ultra (il faut la grille de voxels). Au coucher du soleil, le gros cumulus n'a pas encore un liseré argenté net. La nuit, la pluie reste un peu plus claire qu'avant.
Banc de test : nuit (`night_*`, `clouds_moon`), éclairs (`bolt_*`, `storm_*`), nuages (`sky_*`, `clouds_*`), sous l'eau (`underwater_sea_*`), vagues (`waves_dusk`, `sea_low`), reflets dansants (`pool_wall`, `pool_under`), lampes (`lights_*`).

## [1.12.1] — Correctif : le pack ne se chargeait pas
- **Correction** : Iris refusait de compiler `composite` (« no viable alternative at input 'float coherent' ») : une variable des rayons réfléchis portait un nom réservé du GLSL. Elle est renommée ; le validateur signale désormais ces noms réservés.

## [1.12.0] — Rayons de soleil dans les pièces, rayons réfléchis, halos des lampes, fenêtres lisibles, couleurs qui déteignent, ombres des lampes, reflets dansants
Nouveautés (toutes dans le menu ; tout couper redonne l'image de la 1.11.0 à l'identique au banc) :
- **Rayons de soleil plus lumineux** (Lumière volumétrique, Moyen, Élevé, Ultra ; Performance n'a pas de lumière volumétrique) : la poussière d'une pièce diffuse surtout vers l'avant, donc les rayons des fenêtres et des portes ressortent sans voile gris sur la pièce. Toujours un peu de poussière ; plus quand le soleil est bas (longs rayons dorés) et quand l'air est humide (après la pluie, brume du matin, biomes humides). Curseur **Poussière en intérieur**.
- **Rayons de soleil réfléchis** (Lumière volumétrique, Élevé, Ultra) : le soleil renvoyé par un sol brillant (pierre polie, métal, LabPBR, eau) fait un second rayon, plus faible, dans la poussière et une tache de lumière sur les murs et le plafond. Les miroirs hors écran sont trouvés dans la grille de voxels.
- **Halos des lampes** :
  - **Halos volumétriques** (Élevé, Ultra) : sous la pluie, dans la brume et sous l'eau, les torches, lanternes et lampes s'entourent d'un halo de lumière diffusée. Presque rien par temps sec.
  - **Lueur dans le brouillard** (tous les profils) : version légère par le bloom, la nuit et dans le noir.
  - Curseur **Force des halos des lampes**.
- **Exposition locale** (Post-traitement, tous les profils) : depuis une pièce éclairée par le jour, la fenêtre n'est plus un rectangle blanc, on voit le paysage dehors ; même chose pour l'entrée d'une grotte ou une clairière vue de la forêt. La pièce garde son exposition, sans halo le long des cadres. Curseur **Force de l'exposition locale**.
- **Couleurs qui déteignent** (Éclairage → **GI en espace écran**, Élevé) : les surfaces à l'écran s'éclairent avec leur couleur (un mur rouge au soleil teinte le sol, un mur éclairé par une lampe réchauffe la pièce). Ultra le fait déjà en path tracing. Curseurs de force, portée, directions et échantillons.
- **Ombres des lampes** (Éclairage, Élevé, Ultra sans path tracing) : les torches, lanternes et lampes projettent des ombres douces, nettes au pied d'un objet et floues plus loin ; le verre teinté colore l'ombre, les portes ajourées laissent passer une partie de la lumière. Curseur **Noirceur des ombres des lampes**.
- **Reflets dansants** (Eau et reflets, Élevé, Ultra) : le soleil renvoyé par les vaguelettes danse sur les murs, sous les ponts et les pontons et sur les coques à côté de l'eau, surtout avec un soleil bas. Curseur **Force des reflets dansants**.

Limites connues : rien n'a encore été vu en jeu, seulement au banc de rendu ; le coût réel de chaque effet n'est pas mesuré (le banc est un GPU logiciel). Les rayons réfléchis ne viennent que d'un sol horizontal, et la hauteur du sol est prise sous l'œil. La GI en espace écran ne voit que ce qui est à l'écran : un mur coloré qui sort du cadre cesse de teinter le sol (la lumière de la pièce prend le relais). Le portail du Nether projette maintenant des ombres de lampes.
Banc de test : rayons (`beam_*`), lampes (`lamps_*`), boîte de Cornell (`cornell_*`), bassins (`pool_*`).

## [1.11.0] — Soleil dans les pièces, lumière par les portes ajourées, eau sans stries blanches, reflets réalistes, monde de test
Nouveautés et corrections (toutes dans le menu, l'ancien rendu reste disponible) :
- **Eau : stries blanches corrigées** (nouvel **Aspect de l'eau de près : Réaliste**, Eau, par défaut) :
  - Les traînées blanches et cyan sur l'eau proche face à un soleil bas venaient de la lueur des crêtes (trop forte sur des vaguelettes de quelques centimètres), d'un ciel reflété sans la teinte du crépuscule et d'un remplaçant des nuages hors écran 4 fois trop lumineux. La lueur suit maintenant l'épaisseur réelle de la crête, le ciel reflété garde la couleur du soir.
  - **Reflets des rives** : en Élevé et Ultra, si on coupe les reflets RT, un rayon court dans la grille de voxels reflète encore la rive et les arbres (en sombre) là où le reflet d'écran rate, au lieu du ciel. Avec les reflets RT (réglage des profils), rien ne change.
  - « Classique (1.10) » redonne le rendu de la 1.10.0 à l'identique.
- **Lumière à travers les portes ajourées** (Lumières, Élevé et Ultra) : les portes et trappes fermées dont la texture a des trous laissent passer la lumière des blocs (portes en chêne, jungle, acacia, cerisier, bambou, cuivre, fer ; trappes en chêne, jungle, acacia, cerisier, bambou, palétuvier, carmin, biscornue, cuivre, fer). Une partie seulement passe : curseur **Perte dans les ouvertures** (5 niveaux par défaut). Les portes et trappes sans trous et les murs arrêtent toujours la lumière. En Performance et Moyen, la lumière vanilla passe déjà par toutes les portes.
- **Soleil par les fenêtres** :
  - **Rebond du soleil** (Moyen, Élevé ; Ultra le fait déjà en path tracing) : la tache de soleil au sol éclaire la pièce, avec sa couleur (plancher brun → murs chauds). Curseurs **Force** et **Qualité du rebond du soleil**.
  - **Lumière du jour en intérieur** (tous les profils ; test de toit précis en Élevé et Ultra, ailleurs l'œil sert de repère quand il est dans une pièce) : sous un vrai toit, la lumière du ciel suit l'ouverture des fenêtres au lieu de la valeur vanilla, 4 à 8 fois trop forte à l'intérieur ; plus de voile bleu sur les murs à l'ombre.
  - **Adaptation de l'œil en intérieur** : dans une pièce éclairée par le jour, l'œil s'adapte complètement (la pièce n'est plus sombre et grise à côté de la fenêtre) ; plus de teinte de vision nocturne sur les murs à l'ombre. Grottes, tunnels et nuit inchangés.
  - **Rayons de soleil en intérieur** : un peu de poussière près de l'œil dans les pièces éclairées, les rayons des fenêtres deviennent visibles. Curseur **Poussière en intérieur**.
  - **Lumière de la pièce** (tous les profils) : la lumière qui entre par les fenêtres fait le tour de la pièce et prend la couleur de ses murs et de son sol : chaude dans une pièce en planches, neutre dans une pièce blanche. Au banc, les pièces de Performance, Moyen et Élevé se rapprochent nettement du path tracing d'Ultra (sol brun au lieu de gris-vert ; écart de niveau ×1,5–1,9 → ×1,3). S'adapte en une seconde environ, comme les yeux.
- **Reflets réalistes sur toutes les surfaces** :
  - **Occlusion des reflets** (tous les profils) : sous un toit, un sol poli ou un bloc de métal ne reflète plus le ciel bleu de dehors, mais la pièce autour. Le ciel revient sous une fenêtre ou une porte ouverte.
  - **Reflets des blocs brillants** : comme les reflets des rives, pour les blocs lisses et le verre quand les reflets RT sont coupés (Élevé et Ultra).
  - **Métaux LabPBR** : les métaux prédéfinis du standard LabPBR (fer, or, cuivre...) ont leur vraie couleur de reflet, avec l'assombrissement des bords.
  - **Reflet du disque solaire** : les surfaces très lisses (flaques, verre, LabPBR poli) montrent le soleil à sa vraie taille au lieu d'une tache floue.
  - **Anticrénelage des reflets** (Moyen, Élevé, Ultra) : moins de pixels qui clignotent sur les reflets du soleil.
- **Monde de test** (`dist/SolsticeTestWorld-datapack.zip`) : un pack de données construit 28 zones de test dans un monde plat (fuites de lumière, porte en chêne, salon ensoleillé, galerie des reflets, boîte de Cornell, tunnel de 22 lumières, vitraux, 6 lacs, mer, labo d'ombres, forêt, grotte). Un menu cliquable téléporte et règle l'heure et la météo. Voir le README.
- **Corrections** :
  - Performance et Moyen : une petite tache de soleil (fenêtre) pouvait disparaître dans l'ombre autour d'elle.
  - Pas de fuite de soleil mesurée dans une maison fermée (pierre, Performance à Élevé) : les nouvelles pièces plus claires n'en créent pas.

Limites connues : rien n'a encore été vu en jeu, seulement au banc de rendu. La lumière des portes ajourées a besoin de la grille de voxels (Élevé, Ultra). La lumière de la pièce suit ce qu'on regarde (lissée sur une seconde) ; au coucher du soleil en Performance, un mur face à la fenêtre peut sortir un peu trop orange.
Banc de test : salle (`interior_*`, `cabin_morning`), galerie (`gallery_*`), portes (`leak_holedoor_*`, `leak_trapdoor_*`, `doors_sun*`), eau au soleil bas (`water_sun_*`, `sea_sun_down`), fuites de soleil (`sunleak_*`).

## [1.10.0] — Pluie réaliste, eau des biomes, ombres réalistes, lumière qui ne traverse plus les murs, nuages, nouveau flou de profondeur
Nouveautés et corrections (toutes dans le menu, l'ancien rendu reste disponible) :
- **Pluie** (nouvel **Aspect de la pluie**, Atmosphère) :
  - Les gouttes ne sont plus des fils blancs : 1,6 à 4 mm, longueur donnée par leur vitesse de chute, éclairées par le ciel, le sol et les lampes autour. Elles sont un peu plus sombres qu'un ciel clair et grises sur fond sombre ; blanches seulement pendant un éclair. Curseur **Opacité des gouttes**.
  - Aucune traînée ne vient plus taper l'eau : les gouttes s'effacent juste au-dessus de la surface (geometry shader sur la pluie).
  - Sur l'eau et dans les flaques : un petit cratère puis des ronds qui s'élargissent à chaque impact. Au loin, ils deviennent une rugosité au lieu de scintiller.
  - **Gouttelettes qui rebondissent** (Élevé et Ultra) : chaque impact lance une petite couronne de gouttelettes, sur l'eau comme sur le sol.
  - Pluie au loin et particules d'éclaboussure vanilla éclairées de la même façon (plus de taches blanches carrées). Le voile blanc au sol est retiré.
- **Eau** :
  - **Couleur selon le biome** : la teinte d'eau du biome pilote l'absorption. Marais vert-brun trouble, océans chauds turquoise, océans froids bleu profond, plaines bleu. Peu profonde, l'eau laisse voir le fond ; profonde, elle devient bleu nuit.
  - **Vagues naturelles** (nouveau style par défaut) : longues houles avec le vent, clapot court et irrégulier par-dessus, rafales qui se déplacent. Au loin, l'eau devient un miroir doux et stable.
  - Reflets : un peu flous au loin, traînée scintillante sous un soleil bas ; le verre reflète maintenant les vrais nuages.
  - **Tache blanche au bord des lacs corrigée** : l'écume de rivage dépendait de l'angle de vue et apparaissait sur l'eau calme. Elle n'apparaît plus qu'avec le vent et la pluie, en fine ligne irrégulière.
- **Lumière des blocs qui traversait les murs** : la lumière vanilla sort par une porte, une dalle, un escalier ou une vitre et fait le tour de la maison ; le pack l'affichait sur les murs extérieurs.
  - **Les murs arrêtent la lumière** (Lumières, Élevé et Ultra) : une propagation qui garde la direction de la lumière limite le niveau vanilla. Mur extérieur d'une maison à porte fermée : de 0,19 à 0,0008 (la valeur sans lampe) ; intérieur des pièces à ±2 %. Curseur **Lumière autour des coins**.
  - Les dalles, escaliers, barrières, tapis et portes ouvertes ne comptent plus comme des murs pleins pour les lumières colorées.
  - Ultra : la lumière tracée ne laisse plus passer une lampe située derrière une face. Lumière directionnelle des blocs corrigée.
  - Limites : en Performance et Moyen, la fuite reste (la correction a besoin des lumières colorées). La propagation avance d'un bloc par image : après un chargement ou une nouvelle lampe, la lumière met environ 15 images à se remplir, avec des zones sombres passagères.
- **Ombres** :
  - **Filtre « Réaliste »** (Élevé et Ultra) : pénombre calculée sur la taille réelle du soleil, nette au pied d'un objet et plus douce en s'éloignant ; plus de taches dans les coins, plus de grain au pied des poteaux, plus de fuite de lumière à l'entrée des grottes. Les brins d'herbe et les barrières projettent leur ombre.
  - **Ombre des feuillages** (Moyen, Élevé, Ultra) : ombre douce et large sous les arbres, les toits et les avancées.
  - **Rayons de lumière colorés par le verre** : la lumière volumétrique, les rayons sous l'eau et les godrays d'écran lisent la carte d'ombres colorée. Un vitrail colore le rayon, le verre teinté le bloque. La fine ligne éclairée le long des ombres de verre a disparu.
- **Profondeur de champ** réécrite (toujours désactivée par défaut) : flou réaliste qui suit le FOV, sans grain ni halo ; la main, le paysage vu à travers une vitre ou de l'eau restent nets. Mise au point Iris, **autofocus de zone** ou **manuelle**.
- **Ciel et nuages** :
  - **Style des nuages « détaillé »** (par défaut) : cumulus plus denses, sommets éclairés et bases grises, bords lumineux et lueur près du soleil, lumière du ciel par-dessus et du sol par-dessous. La marche ralentit à la surface du nuage : plus de stries. Sous la pluie, le plafond garde des zones épaisses et minces et pend en rouleaux.
  - **Saturation du ciel** (réglable, 1,3 par défaut) : bleu du jour plus profond, sans changer la lumière reçue par le terrain.
  - **Halo lumineux du soleil** : un halo large et doux autour du disque.
  - **Clair de lune froid** : la lumière de la lune est légèrement bleutée (plus de nuit brunâtre sous une lune basse) ; les nuages de nuit gardent des sommets argentés.
  - **Altocumulus** : couche de petits nuages, expérimentale et désactivée par défaut.
  - Correction : les étoiles ne s'affichent plus en plein jour.
- **Nuit** : les lucioles (les « lumières jaunes ») deviennent une option à part, **désactivée** dans tous les profils. Étoiles plus blanches, planètes plus neutres avec un halo plus petit.

Performances, sans changement d'image (au plus 1/255 d'écart mesuré) : bloom (final −64 %, composite8 −74 %), ombres (filtre écourté dans l'ombre profonde), propagation de la lumière, suréchantillonnage des nuages et de la lumière volumétrique, reflets, path tracing d'Ultra. Au banc (rendu logiciel, indicatif) : −13 % en Élevé et Ultra, −26 % en Performance, à rendu égal.

Passes : la profondeur de champ occupe composite3 à 5 ; TAA, flou de mouvement et bloom passent en composite6, 7 et 8, la somme du bloom en composite9.
Banc de test : maisons à lampes (`leak_*`), lacs par biome (`biome_*`), pluie sur l'eau (`rain_lake_*`), profondeur de champ (`dof_*`), laboratoire d'ombres (`lab_*`).
Vérifié hors jeu uniquement : **rien n'a été vu en jeu**. À vérifier en jeu en priorité : le geometry shader de la pluie, les listes de blocs (dalles, portes…), le coût des nouvelles ombres et des gouttelettes sur une vraie carte graphique.

## [1.9.0] — Matières générées, ombres du terrain lointain, path tracing en mouvement, pluie sur l'eau
Nouveautés (toutes dans le menu, désactivables) :
- **Matières générées** (Matériaux, activé, force réglable) : sans pack de ressources PBR, le relief et la brillance des blocs sont tirés des textures du jeu.
  - Chaque texel prend un petit biseau vers ses voisins plus sombres (joints, fissures, grain), donc la lumière rasante et les reflets accrochent la surface.
  - Les texels clairs brillent un peu plus que les sombres.
  - Terrain seulement, pas les plantes ni les blocs lumineux. L'effet s'efface avant que les texels deviennent plus petits qu'un pixel.
  - Un bloc couvert par un pack LabPBR garde les données du pack.
- **Ombres du terrain lointain** (Atmosphère, activé) : avec Distant Horizons ou Voxy, les reliefs lointains projettent leur ombre sur le terrain lointain (soleil bas derrière une montagne).
  - Calcul en espace écran : seul le relief visible à l'image projette une ombre.
- **Path tracing : stabilité en mouvement** (Lumières, activé) : une zone qui vient d'apparaître (caméra qui bouge, bord de l'écran, objet qui s'écarte) reprend la lumière des surfaces voisines sur le même plan, reçoit plus de rayons pour sa première image et un filtre plus large, au lieu de grésiller quelques images.
- **Pluie** :
  - **Quantité de pluie** réglable (Atmosphère, de 0,25 à 3) : elle agit sur les gouttes proches, la pluie au loin et le voile de pluie.
  - **Les gouttes frappent l'eau** : chaque impact pousse des ronds qui déforment les reflets, jusqu'à 40 blocs. Aucun blanc n'est peint sur l'eau.
  - Sur le sol mouillé, le voile blanc des éclaboussures est réduit de plus de moitié.
  - Les réglages de pluie sont regroupés dans Atmosphère, ceux des flaques dans Eau, les éclairs dans Nuages.

Corrections :
- La texture de normales fournie par Iris sans pack de ressources est une normale plate (127, 127, 255), pas une texture vide : c'est ce cas que les matières générées détectent.

Profils : ils ne sont plus décrits par rapport à une carte graphique précise ni par des chiffres de FPS non mesurés. Performance coupe les matières générées et les ombres du terrain lointain ; les autres les activent.
Banc de test : saut de caméra (`pt_move_*`) pour le path tracing, relief lointain au soleil rasant (`lod_relief`, `voxy_relief`), pluie sur l'eau de près. 80 scènes sans valeur invalide en profils par défaut, Performance et Ultra.
Mesures au banc : après un saut de caméra en grotte, la part de l'image éloignée de la référence convergée passe de 2,5 % à 1,3 % ; les ombres du terrain lointain assombrissent 1,3 % de l'image de la scène de relief.
Vérifié hors jeu uniquement : **rien n'a été vu en jeu**. Les textures du banc sont du bruit, pas celles du jeu : l'aspect des matières générées sur les vraies textures reste à juger en jeu.

## [1.8.0] — Terrain lointain (Distant Horizons, Voxy), pluie et orages, nouveaux effets
Nouveautés (toutes dans le menu, désactivables) :
- **Terrain lointain** (Atmosphère, activé) : compatible **Distant Horizons** et **Voxy**.
  - Le terrain dessiné au-delà de la distance de rendu passe par le même éclairage que le reste : soleil, ciel, brume de distance, nuages devant les montagnes, pluie.
  - Son eau reflète le ciel et le soleil, et reçoit la brume du matin.
  - Le brouillard de bord de monde s'efface tout seul quand un de ces mods est là.
  - Limites : le terrain lointain ne projette pas d'ombre, il n'apparaît pas dans les reflets en espace écran, et son eau ne reflète que le ciel.
  - Voxy : sous l'eau lointaine, le fond est remplacé par un fond uni (Voxy dessine son eau avant notre éclairage).
- **Pluie plus réaliste** :
  - **Pluie au loin** : des rideaux de gouttes jusqu'à 30 blocs, qui voilent le lointain.
  - Des bourrasques font varier la densité de la pluie.
  - Les gouttes s'illuminent pendant un éclair.
- **Éclairs plus réalistes** :
  - Le flash scintille en plusieurs décharges rapides au lieu d'un seul palier.
  - Les surfaces tournées vers la foudre sont plus éclairées que les autres.
  - Le canal de l'éclair a un halo doux, et sa lumière vacille avec les décharges.
  - **Éclairs dans les nuages** : pendant l'orage, des décharges illuminent les nuages de l'intérieur, au loin.
- **Réfraction dans le verre et la glace** : la glace déforme ce qu'on voit à travers, le verre teinté un peu.
- **Ombres des nuages sur l'eau** et **brume sur l'eau** à l'aube (densité réglable).
- **Neige scintillante** au soleil, et **sable mouillé** au bord de l'eau.
- **Profondeur de champ** et **flou de mouvement** (Post-traitement, désactivés par défaut, force réglable). La main reste nette.
- **Feuillage lumineux** : face à un soleil bas, feuilles et herbe laissent passer une lumière chaude.
- **Ciel nocturne plus riche** : planètes, lueur de la haute atmosphère, aurores plus détaillées.
- **Reflets RT en mode léger** pour le profil Haute (option « Rayons sur les surfaces mates » désactivée) : rayons seulement pour l'eau, le verre et les surfaces lisses.

Corrections :
- **Uniforms personnalisés ignorés par Iris** : ils étaient écrits `uniform.float nom = …` au lieu de `uniform.float.nom = …`. D'après le code d'Iris, une telle ligne est écartée sans erreur et la valeur reste à 0.
  - Effets concernés en jeu depuis leur ajout : **flaques**, **gouttes sur l'écran** à la sortie de l'eau, humidité du biome dans le brouillard, aurores des biomes froids.
  - Le banc de test fournissait ces valeurs lui-même, donc il ne voyait pas le problème. Le validateur refuse maintenant cette écriture.

Profils : Performance coupe la pluie au loin, la brume sur l'eau, la réfraction du verre et la neige scintillante ; les autres les activent.
Outils : `tools/gen_programs.py` génère aussi les fichiers Voxy (`voxy.json` et deux patchs par dimension) ; le validateur les compile dans un gabarit du shader de Voxy.
Banc de test : émulation de Distant Horizons (`lod_*`) et de Voxy (`voxy_*`), scènes de profondeur de champ, de flou de mouvement, d'aube sur la mer et d'éclairs. 75 scènes sans valeur invalide en profils par défaut, Performance et Ultra.
Vérifié hors jeu uniquement : **rien n'a été vu en jeu**.
- Distant Horizons et Voxy ne sont testés qu'à travers une émulation écrite d'après leur code et celui d'Iris.
- Voxy demande OpenGL 4.6 et Fabric. Sa version 0.2.19-beta pour 26.2 a été construite contre Iris 1.11.2 : son fonctionnement avec Iris 1.11.4 n'est pas garanti.

## [1.7.0] — Lumière des blocs en ray tracing, reflets sur le verre, eau plus réaliste
Nouveautés (toutes dans le menu, désactivables) :
- **Lumière des blocs en ray tracing** (Éclairage, activée en Ultra, nécessite le path tracing) : torches, lanternes et lampes projettent de vraies ombres.
  - La passe d'ombre recense chaque bloc lumineux dans des cases de 16×16×16 blocs.
  - Chaque surface tire jusqu'à 8 lumières proches et en garde une au hasard, proportionnellement à la lumière qu'elle apporterait (rééchantillonnage d'importance). Elle lance ensuite un rayon d'ombre vers elle à travers les blocs.
  - Moyenné sur les images, ça donne les ombres des piliers et des murs face à une torche, plus douces quand plusieurs lumières se croisent.
  - Les rebonds restent assurés par le path tracing, donc l'ombre n'est jamais noire.
- **Reflets sur le verre et la glace** (Eau et reflets, activés par défaut) :
  - Les vitres reflètent le décor : en espace écran, puis en ray tracing si les reflets RT sont actifs, sinon le ciel.
  - Une vitre a deux faces, donc elle réfléchit environ deux fois plus qu'une surface simple, de plus en plus en lumière rasante. La glace n'en a qu'une.
  - Le soleil et la lune y laissent un éclat net.
  - Le reflet se pose désormais par-dessus la vitre, comme en vrai.
- **Eau plus réaliste** (menu Eau et reflets) :
  - **Type d'eau** : Claire (tropicale), Lac (par défaut), Océan, Trouble. Les coefficients d'absorption et de diffusion suivent ceux mesurés sur des eaux naturelles : le rouge disparaît en quelques mètres, le bleu va loin, et l'eau trouble absorbe le bleu (matière organique). Le Lac par défaut absorbe un peu plus le rouge qu'avant.
  - **Vagues de tempête** : les vagues grossissent de 50 % sous la pluie et jusqu'à +140 % en plein orage (les caustiques suivent).
  - **Lumière à travers les vagues** : face à un soleil bas, le haut des vagues s'illumine de la couleur de l'eau.
  - **Écume sur les rives** : une fine dentelle d'écume animée longe les berges et les murs.

Banc de test : un pilier dans la grotte de test, et nouvelles scènes `glass_house`, `glass_evening` et `sea_sunset`. 59 scènes sans valeur invalide en profils par défaut, Performance et Ultra.
Corrigé avant publication : un nom de variable réservé (`packed`), refusé par certains pilotes mais accepté par notre validateur ; le banc de test l'a attrapé.
Vérifié hors jeu uniquement : **rien n'a été vu en jeu**, FPS à mesurer (surtout l'Ultra).

## [1.6.0] — Reflets en ray tracing, path tracing amélioré
Nouveautés (dans le menu Éclairage, désactivables) :
- **Reflets en ray tracing** (activé en Haute et Ultra) : là où les reflets en espace écran ne voient rien (objet hors de l'écran, caché, derrière le joueur), le rayon réfléchi traverse les blocs autour du joueur. Le bloc touché apparaît **avec sa vraie texture** (lue directement dans l'atlas des blocs, teinte du biome comprise), éclairé par le soleil avec son ombre, le ciel et les lumières des blocs. Les lampes, la lave, etc. brillent dans le reflet. Ça vaut pour l'eau vue d'en haut, la réflexion totale vue de sous l'eau (fond du lac) et les surfaces brillantes ou mouillées. L'espace écran garde l'image exacte partout où il l'a. Réglage : portée des reflets (24 à 96 blocs). Nécessite les lumières colorées.
- **Path tracing amélioré** :
  - **Rebonds multiples** : un rayon qui touche un bloc récupère la lumière indirecte déjà calculée à cet endroit à l'image précédente. Chaque image ajoute donc un rebond, et la lumière circule dans une pièce comme en vrai. Le gain de chaque rebond reste sous 1 (pas d'emballement, testé sur 40 images).
  - **2 rayons par pixel en Ultra** (option 1 ou 2) : deux fois moins de bruit.
  - **Historique bilinéaire** : moins de flou et de traînées quand la caméra bouge, et chaque échantillon est vérifié séparément sur les bords des objets.
  - **Économie dans le noir** : aucun rayon n'est lancé là où il n'y a ni ciel ni lumière de bloc (grottes noires).
  - Un rayon qui s'arrête faute de portée n'est plus traité comme du ciel plein.
- Le code de traversée des voxels est maintenant commun au path tracing et aux reflets (`lib/lighting/voxel_rt.glsl`).

Mémoire : avec les reflets RT, il y a un volume de plus, de 16 Mo (portée normale) ou 54 Mo (grande portée).
Banc de test : nouvelle scène `rt_lake_down` (eau vue de près, reflet hors écran). 56 scènes sans valeur invalide, en profil par défaut et en Ultra.
Vérifié hors jeu uniquement : **rien de tout cela n'a été vu en jeu**. Les FPS du path tracing et des reflets RT restent à mesurer.

## [1.5.0] — Path tracing, journée plus vivante, eau sur l'écran
Nouveautés (toutes dans le menu, désactivables) :
- **Path tracing (GI)** — Éclairage, activé en Ultra : un rayon par pixel (demi-résolution) traverse les blocs autour du joueur (le volume de voxels des lumières colorées, qui retient maintenant la couleur moyenne de chaque bloc). Il rapporte le ciel s'il s'échappe, sinon la lumière renvoyée par le bloc touché : soleil (avec ombre), lumière des blocs, un peu de ciel. Résultat : lumière qui rebondit du sol sur les murs, couleurs qui débordent (vert sous les arbres, orangé autour des torches), ciel réellement bloqué sous les surplombs et dans les grottes, feuillage qui laisse passer un peu de lumière. Accumulé sur ~24 images puis filtré. Réglages : portée des rayons, force du rebond. Nécessite les lumières colorées. **Coût non mesuré** : c'est l'effet le plus lourd du pack.
- **Rafales de vent** : des vagues de vent parcourent l'herbe et les cultures dans le sens du vent (les plantes se couchent au passage puis se redressent) ; les feuilles frémissent.
- **Vie dans l'air** : le jour, pollen et poussières qui dérivent avec le vent et scintillent seulement dans le soleil (davantage à contre-jour) ; les nuits claires, des lucioles clignotent au ras du sol (pas dans les biomes froids ni sous la pluie). Fixés dans le monde comme les braises du Nether.
- **Étalonnage de jour** : en plein jour dehors, couleurs ternes ravivées, hautes lumières un peu plus chaudes, ombres légèrement bleutées, contraste doux. Rien la nuit, sous terre ou sous la pluie.
- **Eau sur l'écran** (demande du joueur) : en sortant de l'eau, un film d'eau ruisselle sur la vue (flou et ondulé), puis se brise en gouttes de toutes tailles qui inversent et floutent l'image comme de vraies petites lentilles, avec un reflet sur le dessus ; quelques grosses gouttes glissent en laissant une traînée, les autres s'évaporent une à une. Tout a disparu après ~9 s.
- **Flaques qui restent après la pluie** (demande du joueur) : le sol sèche en quelques minutes mais l'eau des creux met **6 heures de jeu** par défaut à disparaître (réglable de 1 à 48 h, ou 0 pour l'ancien comportement). Les flaques rétrécissent par les bords, les petites d'abord.

Banc de test : nouvelles scènes `lens_exit_05`, `lens_exit_2`, `lens_exit_5` (0,5 / 2 / 5 s après la sortie de l'eau) et `puddles_after` (flaques au soleil après la pluie). 55 scènes sans valeur invalide, en profil par défaut et en Ultra.
Vérifié hors jeu uniquement : **rien de tout cela n'a été vu en jeu**, et les FPS du path tracing restent à mesurer.

## [1.4.3] — Orages plus denses
- **Pluie d'orage** : pendant un orage, il tombe environ 45 % de gouttes en plus, et le vent les couche davantage (un peu moins qu'en 1.4.2, où l'inclinaison d'orage était trop forte).
- Banc de test : nouvelle scène `rain_storm` (51 scènes sans valeur invalide).

Vérifié hors jeu uniquement : **pas vue en jeu**.

## [1.4.2] — Pluie poussée par le vent
- **Vent dans la pluie** (nouvelle option, menu Nuages et météo, réglable de 0 à 2) : les gouttes tombent en biais au lieu d'être parfaitement verticales, et plus encore pendant les orages. À 0, la pluie redevient verticale comme en 1.4.1.

Vérifié hors jeu uniquement (compilation, 50 scènes sans valeur invalide) : **pas vue en jeu**.

## [1.4.1] — Pluie visible devant le ciel
- **Pluie et neige cachées par les nuages et le brouillard** : elles étaient mélangées à l'image *avant* les nuages et le brouillard, qui les recouvraient ; on ne voyait donc les gouttes que devant le sol proche, presque jamais devant le ciel. Elles ont maintenant leur propre tampon (`colortex9`) ajouté en tout dernier : elles passent devant tout, comme elles tombent juste autour du joueur.
- **Pluie plus fournie** : un deuxième champ de gouttes, décalé et d'un autre pas, croise le premier (plus de profondeur, moins de régularité) ; un peu plus de gouttes, plus claires et un peu plus opaques pour se détacher du ciel gris. De nuit elles restent discrètes, éclairées surtout par les lampes.
- Banc de test : les nappes de pluie n'écrivent plus la profondeur, comme dans Minecraft sous Iris (c'est ce qui masquait le problème ci-dessus).

Vérifié hors jeu uniquement (compilation, 50 scènes sans valeur invalide) : **pas vue en jeu**.

## [1.4.0] — Pluie refaite, braises du Nether
Corrections (retours du joueur) :
- **Braises du Nether qui partent dans tous les sens** quand on avance ou qu'on saute : elles étaient calculées sur trois « coquilles » centrées sur le joueur, donc chaque pas en faisait apparaître d'autres. Elles sont maintenant placées dans le monde (un réseau fixe qui ne fait que monter doucement) : elles restent à leur place quand on marche, tourne ou saute, et défilent normalement.
- **Pluie moche** (la nappe de Minecraft blanchie de la 1.3.0 faisait un code-barres de traits verticaux) : la pluie est refaite goutte par goutte. Les nappes de Minecraft ne servent plus qu'à savoir où il pleut (donc toujours rien sous un toit) ; chacune coupe une tranche dans un champ de gouttes fixé dans le monde. Résultat : des traits fins d'un centimètre, de longueurs et de vitesses différentes, jamais alignés, qui glissent les uns devant les autres quand on bouge, aussi clairs que le ciel derrière eux, et flous donc effacés juste devant les yeux. « Densité de la pluie » règle de nouveau le nombre de gouttes. Si un pack de ressources change la texture de pluie au point qu'elle n'est plus reconnue, on retombe sur la nappe blanchie de la 1.3.0.

Vérifié hors jeu uniquement (compilation, banc de test sans valeur invalide). La pluie du banc imite les nappes de Minecraft 26.2 d'après son code : **pas vue en jeu**.

## [1.3.0] — Mort du dragon, pluie
Corrections (retours du joueur) :
- **Pluie bleue de Minecraft toujours visible** : la « pluie réaliste » de la 1.1.0 ne s'activait presque jamais. Le pack reconnaissait la pluie en regardant 12 points de sa texture, or celle-ci n'est couverte qu'à 2 % : il ne trouvait rien et laissait la pluie d'origine. Les gouttes générées par le shader sont **abandonnées** (jugées laides) : la pluie reprend le rendu classique de Chocapic13 et BSL — la nappe de Minecraft, mais en eau claire, fine et translucide, éclairée par le ciel et les lampes, qui scintille vers le soleil ou la lune. Reconnue texel par texel, donc plus de détection qui échoue. L'option « Densité de la pluie » devient « Opacité de la pluie ».
- **Mort de l'Ender Dragon moche** : depuis Minecraft 26, le dragon mourant est dessiné avec un effet de dissolution dont Iris ne transmet pas le masque aux packs ; le corps restait donc entier puis disparaissait d'un coup, et les rayons passaient par le programme de la foudre (60 fois trop lumineux, une boule blanche). Voir « Mort du dragon » ci-dessous.

Nouveautés (toutes dans le menu, désactivables) :
- **Mort du dragon** : le corps se consume peu à peu par plaques, avec un liseré incandescent (blanc au bord des trous, violet autour) et une peau qui noircit ; son ombre se dissout avec lui. Les rayons deviennent des faisceaux violets à cœur blanc, doux, parcourus d'ondes de lumière (force réglable). Avec les lumières colorées, le dragon mourant éclaire l'île en violet.
- **Éclaboussures de pluie** (Haute et Ultra) : les gouttes éclatent sur le sol mouillé — couronne d'eau qui s'ouvre, gouttelette qui rebondit, petite onde dans les flaques — et les particules bleues d'éclaboussure de Minecraft deviennent des gouttelettes d'eau claire.
- **Mini-flaques** (Haute et Ultra) : de petites flaques se forment dans les creux du sol dès le début de la pluie, s'étendent, puis les grandes flaques se remplissent autour ; elles se résorbent quand la pluie cesse.

Banc de test : il sait maintenant dessiner une entité, la pluie et des particules (dragon factice, nappes de pluie, éclaboussures). 50 scènes sans valeur invalide.
Vérifié hors jeu uniquement. La dissolution et les rayons sont réglés sur un dragon factice (des boîtes), d'après le code de Minecraft 26.2 et d'Iris : **pas vus sur le vrai dragon**. Le bras blanc du joueur n'est pas résolu (cause non trouvée).

## [1.2.0] — Créatures, portails, ciel, lumières dynamiques
Corrections (retours du joueur) :
- **Piglins invisibles** (et bras du joueur blanc, texte des pancartes et des noms) : Minecraft dessine ces modèles dans la passe « translucide », après l'éclairage du pack ; ils retombaient sur un programme qui n'écrit que des données et n'étaient donc jamais éclairés. Nouveaux programmes `gbuffers_entities_translucent`, `gbuffers_block_translucent` et `gbuffers_hand_water` qui les éclairent directement (soleil avec ombre, ciel, lumières des blocs, lumière en main).
- **Eau qui coule moche** (triangles bleus, plaques blanches, vitres) : les nappes en pente étaient traitées comme de l'eau profonde (bleu saturé) et comme un miroir (plaques blanches du ciel ou du soleil). L'eau qui coule est maintenant fine, agitée (reflet large et doux, jamais miroir) et porte des filets d'écume qui suivent le courant.
- **Lave blanche dans le Nether** : seules les veines chaudes brillent fort, la croûte moins ; les surfaces lumineuses ne suivent plus qu'à moitié l'adaptation de l'œil (ni brûlées dans le noir, ni éteintes en plein jour).

Nouveautés (toutes dans le menu, désactivables) :
- **Portail du Nether** : volutes violettes animées, lumineuses. **Portail et passerelle de l'End** : fenêtre sur l'espace, six couches d'étoiles et de voiles qui glissent les unes sur les autres quand on bouge.
- **Ciel selon l'heure** : halo du soleil, couleurs du crépuscule (orangé au-dessus du soleil, rose à l'opposé), halo de la lune, **voie lactée**, **étoiles filantes**, **aurores boréales** (toujours dans les biomes froids, une nuit sur trois ailleurs), **arc-en-ciel** à l'opposé du soleil quand la pluie s'arrête.
- **Lumières dynamiques** : chaque main est une source à part entière, placée à la main (deux couleurs possibles), et la torche tenue projette de fines **ombres** derrière les objets. **Lumière des entités** : blazes, cubes de magma, poulpes luisants, boules de feu, et les objets lumineux tenus par les autres joueurs et créatures ou posés au sol éclairent autour d'eux, en couleur et arrêtés par les murs (nécessite les lumières colorées).
- **Nether** : braises qui montent dans l'air. **End** : nébuleuse et étoiles plus présentes.

Vérifié hors jeu uniquement (compilation, banc de test : 37 scènes sans valeur invalide). Le banc n'a ni créatures ni objets tenus : la correction des piglins et la lumière des entités sont **déduites du code d'Iris, pas vues**. Rien n'a encore été vu en jeu.

## [1.1.0] — Eau, grottes, pluie, relief
Corrections (retours du joueur) :
- **Reflet du soleil en « cubes » sur la mer** : les vagues formaient un quadrillage de facettes plates. Nouveau modèle de vagues (profil lisse, directions en éventail, crêtes qui ondulent), et les rides trop fines pour l'écran deviennent de la rugosité : au loin le reflet s'élargit en traînée douce au lieu de scintiller.
- **Lumières des grottes fausses et trop fortes** : la lumière colorée se propage maintenant comme la lumière de Minecraft (un niveau de moins par bloc), donc un lac de lave ne teinte plus toute une grotte. Blocs lumineux recalibrés (lichen, améthyste, sculk, magma...), yeux d'araignée et d'enderman visibles sans éblouir, exposition automatique moins poussée dans le noir.
- **Eau mal affichée dans les grottes** : les cascades et nappes vues de côté devenaient un bloc bleu opaque (l'épaisseur d'eau était mesurée jusqu'au mur derrière). Les faces latérales sont traitées comme une lame d'un bloc ; l'eau qui coule garde sa pente.
- **Caustiques** : elles étaient presque invisibles, le réseau lumineux au fond de l'eau est maintenant net.
- Normal maps des packs de ressources : l'axe vertical était inversé (relief éclairé du mauvais côté).

Nouveautés (toutes dans le menu, désactivables) :
- **Pluie réaliste** : la texture de pluie de Minecraft est remplacée par de fines gouttes filées générées par le shader, éclairées par le ciel, le soleil et les lampes. Densité réglable. La neige garde sa texture.
- **Relief (POM)** pour les packs de ressources LabPBR avec carte de hauteur : profondeur, qualité et distance réglables. Sans pack, aucun coût. Le PBR LabPBR (rugosité, métal, émission, normales) était déjà pris en charge.
- **Ombres de contact** : petites ombres précises au pied de l'herbe, des rebords et des entités.
- **Rayons** : nouveau réglage « Force des rayons » (1.5 par défaut), rayons plus lisibles vus de côté, et **rayons sous l'eau** qui descendent de la surface.
- **Reflets de l'eau** : l'eau reflète les vrais nuages volumétriques visibles à l'écran. Vue de dessous : fenêtre de Snell (le ciel dans un disque au-dessus de soi) et reflet du fond sur la surface.

Performance :
- Aucune recherche d'ombre là où le ciel n'arrive pas (grottes), ni filtrage dans les zones entièrement à l'ombre.
- Caustiques calculées avec moins d'octaves, et seulement là où le soleil arrive.
- Profils mis à jour : POM et ombres de contact en Haute et Ultra seulement.

Vérifié hors jeu uniquement (compilation de tous les programmes, banc de test : 30 scènes sans valeur invalide). **Pas encore vu en jeu** ; la pluie n'est pas rendue par le banc (motif vérifié à part), et les FPS ne peuvent être mesurés que par le joueur.

## [1.0.3] — Correctif de l'écran vert
- **Cause de l'écran vert et surexposé** : Iris ne reconnaît une option on/off que si un shader contient une ligne `#ifdef NOM` toute simple. Huit options du pack n'étaient testées qu'avec `#if defined NOM` (ombres, lumière volumétrique, lumières colorées, godrays écran, normal mapping, air chaud, halos des lumières, reflets d'objectif). Iris les ignorait donc dans `shaders.properties` et coupait les passes d'ombres, de lumière volumétrique et de lumières colorées, alors que le reste du pack les attendait : l'image affichait un buffer de distance à la place de la lumière du brouillard (vert de plus en plus fort avec la distance, ciel et main blancs).
- Correction : chaque option on/off a maintenant sa ligne de référence dans `lib/settings.glsl`. Les passes d'ombres, de godrays et de lumières colorées tournent enfin en jeu, et ces huit options apparaissent dans le menu et suivent les profils.
- Sécurité : si la passe de lumière volumétrique ne tourne pas, l'image reste normale (sans brume volumétrique) au lieu de virer au vert.
- `tools/validate.py` vérifie désormais cette règle d'Iris, et qu'aucun nom d'option n'est utilisé comme mot ordinaire dans les fichiers `.properties` (Iris le remplacerait par sa valeur).
- Défaut reproduit à l'identique sur le banc de test avant correction ; les ombres, godrays et lumières colorées n'ont **pas encore été vus en jeu**.

## [1.0.2] — Diagnostic
- Nouvelle option **Vue de diagnostic** (menu Post-traitement, désactivée par défaut) : 20 vignettes montrant les étapes internes du rendu (couleurs des blocs, lumière, profondeur, ombres, brouillard, nuages, bloom, exposition...). Sert à localiser un défaut d'affichage à partir d'une seule capture.
- Garde-fous : une valeur invalide (NaN/infini) dans l'image ne peut plus fausser l'exposition automatique ni le bloom, ni rester dans le volume des lumières colorées.
- Cause de l'écran vert et surexposé signalé en jeu : **pas encore identifiée** (non reproductible sur le banc de test).

## [1.0.1] — Correctif
- Correction de l'erreur au chargement « function "signNotZero" is already defined » (sodium_terrain_solid) : Iris ajoute lui-même une fonction de ce nom dans les shaders de terrain Sodium. La nôtre s'appelle désormais `octSignNotZero`.
- `tools/validate.py` refuse maintenant tout nom qu'Iris injecte dans les shaders Sodium (ce que la compilation hors jeu ne voyait pas).

## [1.0.0] — Phase 8 : finitions
- Bloom physique : la scène floutée à 7 échelles (atlas de tuiles construit depuis les mipmaps, filtre tente, moyenne de Karis contre le scintillement), recombinée en B-spline bicubique ; mélange qui conserve l'énergie, plus marqué sous la pluie et sous l'eau.
- Reflets d'objectif optionnels (profil Ultra) : fantômes colorés et halo quand le soleil est visible, suivent la couleur et la force réelles du soleil.
- Profils : bloom léger en Performance, reflets d'objectif en Ultra.
- Halos des lumières dans le brouillard limités aux abords des sources (pas de voile chaud sur toute une nuit).
- README complet (installation, profils, outils), traductions FR/EN de toutes les options.
- Banc de test : scènes dans la lave et la neige poudreuse, vérification NaN sur toutes les scènes.

## [0.7.0] — Phase 7 : Nether et End
- Nether : brume volumétrique teintée selon le biome (rouge, sarcelle dans la vallée des âmes...), couche épaisse au-dessus de l'océan de lave, fumée qui monte lentement, lueur orange de la lave renvoyée par la brume.
- Halos : les torches, la lave, la pierre lumineuse et les portails éclairent la brume autour d'eux (avec les lumières colorées, Haute et Ultra).
- Air chaud : légère ondulation de l'image dans le Nether, plus forte près de la lave, appliquée après le TAA (pas de traînées).
- End : ciel noir étoilé avec une bande de nébuleuse violette et bleue, nappes de brume violette en couches (au-dessus et sous les îles), lumière froide et diffuse aux ombres larges, rayons de lumière dans la brume.
- Flashs de l'End (nouveauté vanilla, transmise par Iris) : halo dans le ciel, brume et îles éclairées un instant.
- Correction importante : le Nether et l'End n'ont pas de lumière du ciel en vanilla ; l'éclairage ambiant ne dépend plus de cette valeur là-bas (la lumière de l'End n'était plus coupée par la protection anti-fuite). Le banc de test reproduit désormais ce comportement.
- Brouillard analytique de repli identique au volumétrique quand la lumière volumétrique est coupée (profil Performance).
- Menu : nouvel écran « Nether et End » ; correction de l'écran « Eau » qui affichait les réglages des nuages, curseurs des nuages ajoutés.

## [0.6.0] — Phase 6 : ciel vivant
- Nuages volumétriques (cumulus) : carte météo 2D + bruit 3D Perlin-Worley (texture 64³ générée par `tools/gen_noise.py`), bords érodés en « chou-fleur », base plate et sommets arrondis.
- Lumière des nuages : intégration qui conserve l'énergie, diffusion multiple par octaves (nuages blancs au soleil, gris dessous), liseré argenté à contre-jour, effet « powder » sur les bords, lumière du ciel selon l'altitude dans le nuage, fondu dans l'atmosphère au loin.
- Ciel qui change : couverture différente chaque jour, vent, couche continue gris foncé sous la pluie (nimbostratus).
- Cirrus en altitude, par bandes fibreuses ; nuages plats en profil Performance et dans les reflets de l'eau.
- Ombres des nuages sur le décor et dans les rayons volumétriques.
- Éclairs : l'éclair illumine les nuages, le ciel et le décor autour de lui.
- Passe nuages en demi-résolution (quart en qualité basse), suréchantillonnage bilatéral partagé avec la lumière volumétrique.
- Profils : nuages plats en Performance, volumétriques 14/24/40 pas de Moyen à Ultra.

## [0.5.0] — Phase 5 : eau et reflets
- Vagues procédurales à crêtes fines (plusieurs couches, dispersion réaliste), détail réduit au loin pour éviter le scintillement.
- Eau physique : réfraction selon la profondeur, absorption (le rouge disparaît en premier), diffusion bleu-vert dans le volume, teinte du biome réglable.
- Reflets : réflexions en espace écran (SSR) avec repli sur le ciel, Fresnel, reflet du soleil et de la lune sur les vagues.
- Caustiques au fond de l'eau, calculées à partir des mêmes vagues (effet de lentille), atténuées avec la profondeur.
- Vue sous l'eau : absorption et diffusion entre l'œil et le décor, lueur vers le soleil, fenêtre de Snell et réflexion totale sous la surface ; brouillards de lave et de neige poudreuse.
- Pluie : blocs mouillés plus sombres et brillants, flaques sur le sol plat exposé au ciel (biomes pluvieux seulement), gouttes en ronds sur l'eau et les flaques.
- SSR des surfaces lisses (métaux, pierre polie, gemmes, glace, flaques) en Haute, toutes surfaces lisses en Ultra.
- Lumière directe du soleil plus faible sous la pluie.
- Profils : SSR ciel seul / eau / eau + blocs brillants / toutes surfaces, vagues 3/4/6/8 couches, caustiques à partir de Moyen.

## [0.4.0] — Phase 4 : lumières réalistes
- Table des émetteurs : chaque source a sa température de couleur réelle (torche 1900 K, lanterne 2000 K, pierre lumineuse 3000 K, lanterne marine 7500 K...) ou sa teinte propre (feu des âmes, redstone, améthyste, obsidienne pleureuse, portails...).
- Lumières colorées (floodfill) : le passage d'ombre voxelise les blocs autour du joueur, un compute shader propage la couleur de chaque source bloc par bloc ; l'intensité reste celle de la lumière vanilla (pas de fuite à travers les murs).
- Lumière directionnelle des blocs : les faces tournées à l'opposé d'une source reçoivent moins de lumière, les normal maps réagissent aux torches.
- Scintillement léger des flammes (torches, feu, bougies, lanternes), limité aux zones éclairées par des flammes.
- Lumière tenue en main (les deux mains), colorée selon l'objet (`item.properties`).
- Culling « safe zone » d'Iris : les blocs proches restent voxelisés même derrière le joueur.
- Profils : lumières colorées off en Performance/Moyen, 64 blocs en Haute, 96 blocs en Ultra.

## [0.3.0] — Phase 3 : godrays, brouillard volumétrique, TAA
- Lumière volumétrique raymarchée dans l'espace de la carte d'ombres (rayons découpés par les feuilles), demi-résolution, pas jitterés, suréchantillonnage bilatéral.
- Milieu physique : brume d'altitude + brume matinale au sol, plus dense par temps de pluie et dans les biomes humides (`humiditySmooth`, lissé).
- Phase de Henyey-Greenstein à deux lobes : rayons surtout visibles face au soleil.
- Godrays écran légers en repli (profil Performance).
- TAA : reprojection caméra, historique Catmull-Rom, clipping de variance en YCoCg, domaine tonemappé anti-ghosting ; netteté adaptative.
- Adaptation de l'œil : exposition automatique (log-moyenne pondérée au centre), plus rapide vers la lumière que vers l'obscurité.
- Profils : volumétrique off/8/12/20 pas.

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
