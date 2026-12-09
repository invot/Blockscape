class_name EconomyRoot
extends Node
## Lane C (P5.2) root. Main installs this scene when the file exists (contract §10,
## CR-040). It owns nothing but the service: `EconomyService` registers itself as
## ServiceLocator &"economy" and as its SaveService provider from its own `_ready`,
## exactly like the other lane roots.
##
## No world geometry, no tool and no HUD node here: the budget loop is data, its one
## surface is `ui/economy/MonthlyReportCard.tscn`, and systems never touch widgets
## (skills/01 §1). The card reaches this service through ServiceLocator and offers the
## emergency loans on the bus.

@onready var service: EconomyService = %EconomyService
