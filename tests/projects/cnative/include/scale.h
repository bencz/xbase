/* A header of the test library CNATIVE's C sources, from its project's includes. */
#ifndef CNATIVE_SCALE_H
#define CNATIVE_SCALE_H

#include <stdint.h>

/* n times the project's SCALE (a define), plus the cflags' OFFSET. */
static inline int64_t scaled(int64_t n) { return n * SCALE + OFFSET; }

#endif
