# main script for motorcycle
# serves as bridge between scripts 
extends Node3D

# components
var components:Dictionary

# initialize
func _ready() -> void:
	
	# get components
	for node in get_children():
		components.set(node.name,node)

# process
func _physics_process(delta: float) -> void:
	
	if components.has("balance"):
		components.balance.process(delta)
	
	if components.has("engine"):
		components.engine.process(delta)
