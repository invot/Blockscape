class_name SentimentRoot
extends Node
## Lane S3 root (P4.3). P4.1's `AgentRoot` instantiates this scene when
## `systems/sim/sentiment/SentimentRoot.tscn` exists, so the subjective layer ships
## without editing another lane's root (skills/10 §2). It owns the SentimentService
## child and nothing else: no card, no camera, no UI reference.

@onready var sentiment: SentimentService = %SentimentService


func get_service() -> SentimentService:
	return sentiment
