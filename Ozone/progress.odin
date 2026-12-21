package ozone

import "core:fmt"
import "core:os"
import "core:sync"
import "nailu:gpu"

Unwrap_Step :: enum i32 {
	Preparing, Texture, Features, Parts, Sorting, Borders, Plates, Hidden, Field, Symmetry,
	Visibility, Cutting, Straightening, Stacking, Packing, Refining, Metrics,
	AtlasInput, AtlasCharts, AtlasPack, AtlasOutput,
}
step_labels := [?]string{
	"Preparing mesh", "Texture edges", "Feature lines", "Segmenting parts", "Sorting part edges", "Refining part borders",
	"Thin plates", "Hidden faces", "Solving cross field", "Finding symmetry",
	"Visibility rays", "Cutting and flattening", "Straightening strips",
	"Stacking charts", "Packing charts", "Optimizing pack cuts", "Measuring UVs",
	"xatlas input", "xatlas charts", "xatlas packing", "xatlas output",
}
current_step: Unwrap_Step
active_darts: int

step_begin :: proc(step: Unwrap_Step) {
	sync.atomic_store(&current_step, step)
}

Run_Meter :: struct {
	step: Unwrap_Step,
	start, entered, sample, cpu, load: f64,
	gpu_ns: i64,
	gpu_load: f64,
}

meter_text :: proc(m: ^Run_Meter, now: f64) -> string {
	if dt := now - m.sample; dt >= 0.5 {
		cpu, ns := process_seconds(), sync.atomic_load(&gpu.work_ns)
		m.load = 100 * (cpu - m.cpu) / (dt * f64(max(1, os.get_processor_core_count())))
		m.gpu_load = 100 * f64(ns - m.gpu_ns) / (dt * 1e9)
		m.cpu, m.gpu_ns, m.sample = cpu, ns, now
	}
	raster := "GPU raster off"
	when ODIN_OS == .Windows {
		raster = fmt.tprintf("GPU calls %.0f%%", clamp(m.gpu_load, 0, 100))
	}
	return fmt.tprintf("Total %.1f s   CPU %.0f%%   %s", now-m.start, clamp(m.load, 0, 100), raster)
}
