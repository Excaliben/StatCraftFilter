# Stat Craft Filter

Addon pour **World of Warcraft: Forever** (interface 16001).
*English version below.*

## Français

Stat Craft Filter ajoute à la fenêtre de métiers un panneau qui filtre la liste des recettes **par statistique**.
Tu coches les stats qui t'intéressent, tu valides, et la liste de Blizzard ne montre plus que les recettes
qui donnent ces stats.

### Fonctions
- **Filtre par stat** : Force, Agilité, Endurance, Intelligence, Esprit, et les stats secondaires
  (armure, critique, toucher, défense, résistances, puissance d'attaque, dégâts des sorts, puissance de soins).
- **Mode « au moins une » ou « toutes à la fois »** des stats cochées, réglable dans le panneau.
- **Consommables** : les plats et autres objets « Utiliser : » sont reconnus d'après le texte de leur effet.
- **Liste du panneau triée par valeur** : les recettes qui donnent le plus des stats choisies en premier,
  avec leurs stats sous le nom.
- **Clic sur une recette du panneau** : elle est sélectionnée dans la liste de Blizzard, prête à fabriquer.
- Le panneau s'ouvre à côté de la fenêtre de métiers, à la même hauteur, après la colonne d'onglets.
- Après « Valider », les cases se replient et laissent la place à la liste ; un clic sur le résumé du filtre les rouvre.
- Panneau déplaçable (position retenue pour chaque fenêtre) et de taille réglable (80 à 120 %).
- **Icône dans la barre de titre** des métiers et de l'hôtel des ventes : grise sans filtre, en couleur si un filtre est actif.
  Clic gauche : panneau ; clic droit : options. Bouton de mini-carte déplaçable.
- **Options** : pour les métiers et pour l'hôtel des ventes, ouverture automatique, par l'icône seulement, ou désactivé ;
  métiers activés ou non, mémoire du filtre par métier.
- **Hôtel des ventes** : après une recherche, le panneau liste les objets trouvés qui ont les stats cochées, triés
  par valeur, avec leur prix. Un clic lance la recherche de l'objet. Les objets à suffixe (« de l'ours ») sont
  reconnus automatiquement ; ouvrir un objet confirme ses stats exactes.
- Noms colorés selon la rareté de l'objet.
- **EllesmereUI** : s'il est installé, le panneau prend son style (fond, bordure, police, couleur).
- Ignoré pour la récolte, la pêche, le secourisme et l'archéologie.

L'addon ne fait qu'afficher et filtrer : il ne lance aucun craft ni achat, tout reste un clic du joueur.

### Commandes
- `/scf` : ouvre ou ferme le panneau.
- `/scf options` : ouvre les options (aussi dans Options > AddOns).
- `/scf debug` : fenêtre de diagnostic, à copier (Ctrl+A, Ctrl+C) pour signaler un problème.

### Installation
Copier le dossier `StatCraftFilter` dans `World of Warcraft\_forever_\Interface\AddOns`, puis relancer le jeu.

## English

Stat Craft Filter adds a panel to the profession window that filters the recipe list **by stat**.
Tick the stats you want, apply, and Blizzard's list only shows the recipes that give those stats.

### Features
- **Filter by stat**: Strength, Agility, Stamina, Intellect, Spirit, plus secondary stats
  (armor, critical strike, hit, defense, resistances, attack power, spell damage, healing power).
- **"Any" or "all at once"** matching for the ticked stats, set in the panel.
- **Consumables**: food and other "Use:" items are recognized from their effect text.
- **Panel list sorted by value**: recipes giving the most of the chosen stats come first,
  with their stats shown under the name.
- **Click a recipe in the panel**: it gets selected in Blizzard's list, ready to craft.
- The panel opens next to the profession window, at the same height, past the tab column.
- After "Apply" the stat boxes fold away to leave room for the list; click the filter summary to bring them back.
- Movable panel (position remembered for each window), adjustable size (80 to 120%).
- **Title bar icon** on the profession window and the auction house: gray without a filter, colored when one is active.
  Left-click: panel; right-click: options. Draggable minimap button.
- **Options**: for professions and for the auction house, open automatically, with the icon only, or disabled;
  per-profession on/off, per-profession filter memory.
- **Auction house**: after a search, the panel lists the results that have the ticked stats, sorted by value, with
  their price. Clicking one searches for that item. Items with a suffix ("of the Bear") are recognized
  automatically; opening an item confirms its exact stats.
- Names colored by item rarity.
- **EllesmereUI**: when installed, the panel takes on its look (background, border, font, color).
- Skipped for gathering, fishing, first aid and archaeology.

The addon only displays and filters: it never crafts or buys anything, every action stays a player click.

### Commands
- `/scf`: show or hide the panel.
- `/scf options`: open the options (also in Options > AddOns).
- `/scf debug`: diagnostic window, copy it (Ctrl+A, Ctrl+C) to report a problem.

### Install
Copy the `StatCraftFilter` folder into `World of Warcraft\_forever_\Interface\AddOns`, then restart the game.

## Licence / License
All Rights Reserved — voir / see [LICENSE.txt](LICENSE.txt).
