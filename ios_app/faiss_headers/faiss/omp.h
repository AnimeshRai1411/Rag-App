#ifndef _OMP_H
#define _OMP_H

#ifdef __cplusplus
extern "C" {
#endif

typedef int omp_lock_t;
typedef int omp_nest_lock_t;

static inline int omp_get_max_threads(void) { return 1; }
static inline int omp_get_num_threads(void) { return 1; }
static inline int omp_get_thread_num(void) { return 0; }
static inline void omp_set_num_threads(int n) { (void)n; }
static inline double omp_get_wtime(void) { return 0.0; }
static inline int omp_get_nested(void) { return 0; }
static inline void omp_set_nested(int n) { (void)n; }
static inline int omp_in_parallel(void) { return 0; }
static inline int omp_get_level(void) { return 0; }
static inline int omp_get_num_procs(void) { return 1; }
static inline void omp_init_lock(omp_lock_t* lock) { (void)lock; }
static inline void omp_destroy_lock(omp_lock_t* lock) { (void)lock; }
static inline void omp_set_lock(omp_lock_t* lock) { (void)lock; }
static inline void omp_unset_lock(omp_lock_t* lock) { (void)lock; }
static inline int omp_test_lock(omp_lock_t* lock) { (void)lock; return 1; }
static inline void omp_init_nest_lock(omp_nest_lock_t* lock) { (void)lock; }
static inline void omp_destroy_nest_lock(omp_nest_lock_t* lock) { (void)lock; }
static inline void omp_set_nest_lock(omp_nest_lock_t* lock) { (void)lock; }
static inline void omp_unset_nest_lock(omp_nest_lock_t* lock) { (void)lock; }
static inline int omp_test_nest_lock(omp_nest_lock_t* lock) { (void)lock; return 1; }

#ifdef __cplusplus
}
#endif

#endif
