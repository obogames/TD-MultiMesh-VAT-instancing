extends CSGMesh3D


func _ready() -> void:
	var mesh_arrays = mesh.surface_get_arrays(0)

	var vertices = mesh_arrays[Mesh.ARRAY_VERTEX]
	var normals = mesh_arrays[Mesh.ARRAY_NORMAL]
	var uvs = mesh_arrays[Mesh.ARRAY_TEX_UV]

	print(name, " Vertices: ", len(vertices), " Normals: ", len(normals))
