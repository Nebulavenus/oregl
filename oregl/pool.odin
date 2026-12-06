package oregl

import "base:runtime"

Pool_Slot :: struct($T: typeid) {
	item:  T,
	gen:   u32,
	alive: bool,
}

Pool :: struct($T: typeid) {
	slots:     [dynamic]Pool_Slot(T),
	free_list: [dynamic]u32,
	count:     int,
}

@(private="package")
pool_init :: proc(p: ^Pool($T), allocator: runtime.Allocator) {
	p.slots = make([dynamic]Pool_Slot(T), allocator)
	p.free_list = make([dynamic]u32, allocator)
	p.count = 0
}

@(private="package")
pool_destroy :: proc(p: ^Pool($T)) {
	delete(p.slots)
	delete(p.free_list)
	p.slots = nil
	p.free_list = nil
	p.count = 0
}

@(private="package")
pool_alloc :: proc(p: ^Pool($T), item: T) -> Handle {
	idx: u32
	if len(p.free_list) > 0 {
		idx = pop(&p.free_list)
		slot := &p.slots[idx]
		slot.item = item
		slot.alive = true
		p.count += 1
		return Handle{id = idx + 1, gen = slot.gen}
	}

	idx = u32(len(p.slots))
	append(&p.slots, Pool_Slot(T){
		item  = item,
		gen   = 1,
		alive = true,
	})
	p.count += 1
	return Handle{id = idx + 1, gen = 1}
}

@(private="package")
pool_is_valid :: proc(p: ^Pool($T), h: Handle) -> bool {
	if h.id == 0 {
		return false
	}
	idx := int(h.id - 1)
	if idx < 0 || idx >= len(p.slots) {
		return false
	}
	slot := &p.slots[idx]
	return slot.alive && slot.gen == h.gen
}

@(private="package")
pool_get :: proc(p: ^Pool($T), h: Handle) -> (^T, bool) {
	if !pool_is_valid(p, h) {
		return nil, false
	}
	return &p.slots[h.id - 1].item, true
}

@(private="package")
pool_free :: proc(p: ^Pool($T), h: Handle) -> (T, bool) {
	zero: T
	if !pool_is_valid(p, h) {
		return zero, false
	}
	idx := h.id - 1
	slot := &p.slots[idx]
	val := slot.item
	slot.item = zero
	slot.alive = false
	slot.gen += 1
	if slot.gen == 0 {
		slot.gen = 1
	}
	append(&p.free_list, idx)
	p.count -= 1
	return val, true
}
