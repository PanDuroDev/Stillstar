class_name FluvialErosion
extends RefCounted
## Carves branching valleys and ridges by balancing uplift against river erosion.
##
## Uses the stream power law, dh/dt = uplift - k * sqrt(drainage area) * slope, solved
## implicitly from the outlets upstream. This is the model behind Cordonnier et al. 2016,
## "Large Scale Terrain Generation from Tectonic Uplift and Fluvial Erosion".

const NEIGHBOURS: Array[Vector2i] = [
	Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
	Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1),
]

## Share of the difference to its neighbours that a cell loses per step.
const CREEP := 0.16


## Grids are size x size in row order with square cells, in metres. Cells without uplift
## keep their height and act as outlets, and no cell is cut below its floor. One unit of uplift is one metre per step.
static func carve(
	heights: PackedFloat32Array, uplift: PackedFloat32Array, floors: PackedFloat32Array, size: int,
	cell: float, steps: int
) -> PackedFloat32Array:
	var land := heights.duplicate()
	var rising := PackedInt32Array()
	for index in range(land.size()):
		if uplift[index] > 0.0:
			rising.append(index)
	var rates := PackedFloat32Array()
	rates.resize(land.size())
	for step in range(steps):
		var receivers := _find_receivers(land, uplift, size)
		var donors := PackedInt32Array()
		donors.resize(land.size())
		for index in rising:
			if receivers[index] != index:
				donors[receivers[index]] += 1
		# From the ridges down: every cell comes after all the cells that drain into it.
		var order := PackedInt32Array()
		var area := PackedFloat32Array()
		area.resize(land.size())
		area.fill(cell * cell)
		for index in rising:
			if donors[index] == 0:
				order.append(index)
		var next := 0
		while next < order.size():
			var index := order[next]
			next += 1
			var receiver := receivers[index]
			if receiver == index:
				continue
			area[receiver] += area[index]
			donors[receiver] -= 1
			if donors[receiver] == 0 and uplift[receiver] > 0.0:
				order.append(receiver)
		# From the outlets up, so that each receiver already has its new height.
		for position in range(order.size() - 1, -1, -1):
			var index := order[position]
			var receiver := receivers[index]
			var raised := land[index] + uplift[index]
			if receiver == index:
				land[index] = raised # A pit rises until it spills over.
				continue
			var is_diagonal := index % size != receiver % size and index / size != receiver / size
			var rate := sqrt(area[index]) / (cell * (1.4142 if is_diagonal else 1.0))
			land[index] = maxf((raised + rate * land[receiver]) / (1.0 + rate), floors[index])
		land = _creep(land, uplift, size)
	return land


## Soil creep rounds the ridges and keeps valleys from crowding together.
static func _creep(
	land: PackedFloat32Array, uplift: PackedFloat32Array, size: int
) -> PackedFloat32Array:
	var rows: Array[PackedFloat32Array] = []
	rows.resize(size)
	var fill := func(row: int) -> void:
		var values := land.slice(row * size, (row + 1) * size)
		if row > 0 and row < size - 1:
			for column in range(1, size - 1):
				var index := row * size + column
				if uplift[index] > 0.0:
					var around := land[index - 1] + land[index + 1] + land[index - size] + land[index + size]
					values[column] += (around - 4.0 * land[index]) * CREEP
		rows[row] = values
	WorkerThreadPool.wait_for_group_task_completion(WorkerThreadPool.add_group_task(fill, size))
	var smoothed := PackedFloat32Array()
	for row in rows:
		smoothed.append_array(row)
	return smoothed


## A repeatable random value from 0 to 1.
static func _roughness(value: int) -> float:
	value = (value ^ 61) ^ (value >> 16)
	value = (value * 9) & 0xffffffff
	value = ((value ^ (value >> 4)) * 0x27d4eb2d) & 0xffffffff
	return float((value ^ (value >> 15)) & 0xffff) / 65535.0


## The steepest downhill neighbour of every cell, or the cell itself in a pit.
static func _find_receivers(
	land: PackedFloat32Array, uplift: PackedFloat32Array, size: int
) -> PackedInt32Array:
	var rows: Array[PackedInt32Array] = []
	rows.resize(size)
	var fill := func(row: int) -> void:
		var found := PackedInt32Array()
		found.resize(size)
		for column in range(size):
			var index := row * size + column
			found[column] = index
			if uplift[index] <= 0.0:
				continue
			var steepest := 0.0
			for side in range(8):
				var x := column + NEIGHBOURS[side].x
				var z := row + NEIGHBOURS[side].y
				if x < 0 or z < 0 or x >= size or z >= size:
					continue
				var other := z * size + x
				var slope := (land[index] - land[other]) * (1.0 if side < 4 else 0.7071)
				# Uneven rock keeps the valleys from following the grid.
				slope *= 0.6 + 0.8 * _roughness(index * 8 + side)
				if slope > steepest:
					steepest = slope
					found[column] = other
		rows[row] = found
	WorkerThreadPool.wait_for_group_task_completion(WorkerThreadPool.add_group_task(fill, size))
	var receivers := PackedInt32Array()
	for row in rows:
		receivers.append_array(row)
	return receivers
