// Default story-mode teams (level 50, standard competitive EV spread).
// Sets are plain Showdown set objects; the sidecar packs them with Teams.pack.

export const DEFAULT_PLAYER_TEAM = [
  {
    name: 'Scorbunny',
    species: 'Scorbunny',
    ability: 'Blaze',
    moves: ['Ember', 'Quick Attack', 'Double Kick', 'Agility'],
    nature: 'Jolly',
    evs: {atk: 252, spe: 252, hp: 4},
    level: 50,
  },
  {
    name: 'Grookey',
    species: 'Grookey',
    ability: 'Overgrow',
    moves: ['Razor Leaf', 'Branch Poke', 'Rock Tomb', 'Growth'],
    nature: 'Adamant',
    evs: {atk: 252, spe: 252, hp: 4},
    level: 50,
  },
  {
    name: 'Sobble',
    species: 'Sobble',
    ability: 'Torrent',
    moves: ['Water Gun', 'Quick Attack', 'Mud-Slap', 'Growl'],
    nature: 'Modest',
    evs: {spa: 252, spe: 252, hp: 4},
    level: 50,
  },
];

export const DEFAULT_ENEMY_TEAM = [
  {
    name: 'Rookidee',
    species: 'Rookidee',
    ability: 'Keen Eye',
    moves: ['Peck', 'Fury Attack', 'Rock Smash'],
    nature: 'Jolly',
    evs: {atk: 252, spe: 252, hp: 4},
    level: 50,
  },
  {
    name: 'Yamper',
    species: 'Yamper',
    ability: 'Ball Fetch',
    moves: ['Tackle', 'Nuzzle', 'Bite'],
    nature: 'Adamant',
    evs: {atk: 252, spe: 252, hp: 4},
    level: 50,
  },
  {
    name: 'Chewtle',
    species: 'Chewtle',
    ability: 'Strong Jaw',
    moves: ['Water Gun', 'Bite', 'Tackle'],
    nature: 'Adamant',
    evs: {atk: 252, hp: 252, def: 4},
    level: 50,
  },
];
