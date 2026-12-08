extends "res://assets/worlds/roblox/spaces/conspiracy.gd"
# Roblox Rhythia space "Inverted Conspiracy" (InvertedConspiracyScript): the
# Conspiracy space in black on white, with its own sky.

func _init():
	slug = "inverted_conspiracy"
	inverted = true
	look = {"bg": Color8(243, 242, 231)} # (its sky is a flat cream)
