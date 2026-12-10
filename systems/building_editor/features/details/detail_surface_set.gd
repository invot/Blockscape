class_name DetailSurfaceSet
extends RoofSurfaceSet
## BC3.3 — the details-side surface accumulator.
##
## Winding is inherited from RoofSurfaceSet, the roof module's correct form: a
## triangle added with the normal the player should see is stored facing that way,
## which is what Godot draws (front face = negated right-hand cross, CR-009). The
## shared MeshSurfaceSet still flips the other way in this checkout, so the details
## path must not use it until the assembly handoff fixes that helper once.
##
## This is a thin subclass on purpose: one implementation of the winding rule, two
## names, so BC4.2 can merge roofs and details without a third copy. When the shared
## helper is corrected, both names can be retired together.
