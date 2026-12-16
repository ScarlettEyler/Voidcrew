#!/usr/bin/env python3
"""Create the initial spatial policy used by the real-BYOND training arena.

The shape must match VOIDCREW/modules/alt_player/alt_player_training_policy.dm:
    observation = 11 scalar features + 5x5 egocentric walkability grid
    actions     = 8 movement directions, attack, wait

This is intentionally untrained random weights. The in-game REINFORCE loop
updates the last layer from real arena episodes.
"""
from __future__ import annotations

import json
import random
from pathlib import Path

SEED = 20261216
INPUT_SIZE = 36
OUTPUT_SIZE = 10
HIDDEN = (32, 32)
OUTPUT_PATH = Path("voidcrew/modules/alt_player/training_policy.json")


def random_layer(fan_in: int, fan_out: int, scale: float):
    return {
        "weights": [
            [random.uniform(-scale, scale) for _ in range(fan_in)]
            for _ in range(fan_out)
        ],
        "bias": [0.0 for _ in range(fan_out)],
    }


def main():
    random.seed(SEED)
    layers = [
        random_layer(INPUT_SIZE, HIDDEN[0], 0.35),
        random_layer(HIDDEN[0], HIDDEN[1], 0.35),
        # Keep the initial action distribution close to uniform.
        random_layer(HIDDEN[1], OUTPUT_SIZE, 0.05),
    ]
    payload = {
        "version": 1,
        "input_size": INPUT_SIZE,
        "output_size": OUTPUT_SIZE,
        "layers": layers,
        "training": {
            "state": "untrained",
            "features": [
                "self_hp", "target_hp", "distance_over_8",
                "target_dx_over_8", "target_dy_over_8", "line_of_sight",
                "goal_is_kill", "self_has_gun", "self_gun_can_shoot",
                "target_has_gun", "target_adjacent",
                "5x5_walkability_grid",
            ],
            "actions": [
                "north", "northeast", "east", "southeast",
                "south", "southwest", "west", "northwest",
                "attack", "wait",
            ],
        },
    }
    OUTPUT_PATH.parent.mkdir(parents=True, exist_ok=True)
    OUTPUT_PATH.write_text(json.dumps(payload, indent=2), encoding="utf-8")
    print(f"wrote {OUTPUT_PATH} ({OUTPUT_PATH.stat().st_size} bytes)")


if __name__ == "__main__":
    main()
