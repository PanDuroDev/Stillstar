class_name PlantTile
extends Resource
## The plants of one terrain tile, 8 bytes each. tools/plant_world.py describes the format.

const HEAD_BYTES := 16
const PLANT_BYTES := 8

@export var data: PackedByteArray


## The plants of some meshes as Terrain3D keeps them: mesh id -> cell -> transforms, colours,
## and whether the cell is to be drawn anew. Runs on a worker thread.
func unpack(meshes: PackedInt32Array) -> Dictionary:
	var found := {}
	var count := data.decode_u32(0)
	var at := 4 + count * HEAD_BYTES
	for index in range(count):
		var head := 4 + index * HEAD_BYTES
		var mesh := data.decode_u32(head)
		var amount := data.decode_u32(head + 12)
		if mesh in meshes:
			var cell := Vector2i(data.decode_u32(head + 4), data.decode_u32(head + 8))
			var spots: Array[Transform3D] = []
			spots.resize(amount)
			for plant in range(amount):
				var from := at + plant * PLANT_BYTES
				var size := data.decode_u8(from + 7) / 50.0
				var turn := data.decode_u8(from + 6) * TAU / 256.0
				var c := cos(turn) * size
				var s := sin(turn) * size
				spots[plant] = Transform3D(
					Vector3(c, 0.0, -s), Vector3(0.0, size, 0.0), Vector3(s, 0.0, c),
					Vector3(data.decode_u16(from) / 256.0, data.decode_s16(from + 4) / 64.0, data.decode_u16(from + 2) / 256.0)
				)
			var colors := PackedColorArray()
			colors.resize(amount)
			colors.fill(Color.WHITE)
			(found.get_or_add(mesh, {}) as Dictionary)[cell] = [spots, colors, true]
		at += amount * PLANT_BYTES
	return found


## How many plants of each mesh the tile holds.
func counts() -> Dictionary[int, int]:
	var found: Dictionary[int, int] = {}
	for index in range(data.decode_u32(0)):
		var head := 4 + index * HEAD_BYTES
		var mesh := data.decode_u32(head)
		found[mesh] = found.get(mesh, 0) + data.decode_u32(head + 12)
	return found


static func pack(plants: Dictionary) -> PackedByteArray:
	var heads := PackedByteArray()
	var body := PackedByteArray()
	var count := 0
	for mesh: int in plants:
		for cell: Vector2i in plants[mesh]:
			var spots: Array = plants[mesh][cell][0]
			if spots.is_empty():
				continue
			count += 1
			var head := PackedByteArray()
			head.resize(HEAD_BYTES)
			head.encode_u32(0, mesh)
			head.encode_u32(4, cell.x)
			head.encode_u32(8, cell.y)
			head.encode_u32(12, spots.size())
			heads.append_array(head)
			var part := PackedByteArray()
			part.resize(spots.size() * PLANT_BYTES)
			for plant in range(spots.size()):
				var spot: Transform3D = spots[plant]
				var from := plant * PLANT_BYTES
				part.encode_u16(from, clampi(roundi(spot.origin.x * 256.0), 0, 65535))
				part.encode_u16(from + 2, clampi(roundi(spot.origin.z * 256.0), 0, 65535))
				part.encode_s16(from + 4, clampi(roundi(spot.origin.y * 64.0), -32768, 32767))
				part.encode_u8(from + 6, roundi(fposmod(spot.basis.get_euler().y, TAU) / TAU * 256.0) % 256)
				part.encode_u8(from + 7, clampi(roundi(spot.basis.y.length() * 50.0), 1, 255))
			body.append_array(part)
	var whole := PackedByteArray([0, 0, 0, 0])
	whole.encode_u32(0, count)
	whole.append_array(heads)
	whole.append_array(body)
	return whole
