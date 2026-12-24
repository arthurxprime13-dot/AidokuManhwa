// Reads the main thread's call stack while it is stalled, for the activity log.
// Nothing may allocate or take a lock while the thread is suspended.

#include <mach/mach.h>
#include <mach-o/dyld.h>
#include <mach-o/loader.h>
#include <stdint.h>
#include <string.h>

int32_t aidoku_thread_stack(uint32_t thread, uintptr_t *out, int32_t max) {
#if defined(__arm64__)
    if (max < 2 || thread_suspend(thread) != KERN_SUCCESS) return 0;
    int32_t count = 0;
    arm_thread_state64_t state;
    mach_msg_type_number_t size = ARM_THREAD_STATE64_COUNT;
    if (thread_get_state(thread, ARM_THREAD_STATE64, (thread_state_t)&state, &size) == KERN_SUCCESS) {
        const uintptr_t mask = 0x0000007fffffffffULL; // drop pointer authentication bits
        uintptr_t frame = (uintptr_t)arm_thread_state64_get_fp(state) & mask;
        out[count++] = (uintptr_t)arm_thread_state64_get_pc(state) & mask;
        while (count < max && frame != 0 && (frame & 7) == 0) {
            uintptr_t pair[2] = {0, 0};
            vm_size_t got = 0;
            if (vm_read_overwrite(mach_task_self(), frame, sizeof(pair), (vm_address_t)pair, &got) != KERN_SUCCESS
                || got != sizeof(pair)) break;
            uintptr_t next = pair[0] & mask;
            uintptr_t back = pair[1] & mask;
            if (back == 0) break;
            out[count++] = back;
            if (next <= frame) break;
            frame = next;
        }
    }
    thread_resume(thread);
    return count;
#else
    return 0;
#endif
}

// The executable's build UUID. It matches the dSYM kept with the build.
int32_t aidoku_build_uuid(uint8_t *out) {
    for (uint32_t i = 0; i < _dyld_image_count(); i++) {
        const struct mach_header_64 *header = (const struct mach_header_64 *)_dyld_get_image_header(i);
        if (!header || header->magic != MH_MAGIC_64 || header->filetype != MH_EXECUTE) continue;
        const uint8_t *cursor = (const uint8_t *)(header + 1);
        for (uint32_t c = 0; c < header->ncmds; c++) {
            const struct load_command *command = (const struct load_command *)cursor;
            if (command->cmd == LC_UUID) {
                memcpy(out, ((const struct uuid_command *)command)->uuid, 16);
                return 1;
            }
            cursor += command->cmdsize;
        }
    }
    return 0;
}
