class_name BackgroundCuts
extends Node
## Cuts meshes on other threads, because breaking a large stone takes longer than a frame.
## The answer comes back on the main thread a few frames later.

class Job:
	var task: int
	var answer: Array = []
	var done: Callable

var _jobs: Array[Job] = []


func _ready() -> void:
	set_process(false)


## `work` returns an array and must not touch the scene; `done` receives that array.
func run(work: Callable, done: Callable) -> void:
	var job := Job.new()
	job.done = done
	job.task = WorkerThreadPool.add_task(func() -> void: job.answer.assign(work.call()))
	_jobs.append(job)
	set_process(true)


func _process(_delta: float) -> void:
	for index in range(_jobs.size() - 1, -1, -1):
		var job := _jobs[index]
		if WorkerThreadPool.is_task_completed(job.task):
			WorkerThreadPool.wait_for_task_completion(job.task)
			_jobs.remove_at(index)
			job.done.call(job.answer)
	set_process(not _jobs.is_empty())


func _exit_tree() -> void:
	for job in _jobs:
		WorkerThreadPool.wait_for_task_completion(job.task)
	_jobs.clear()
