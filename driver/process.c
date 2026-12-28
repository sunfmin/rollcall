#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif
#include <stddef.h>
#include <stdint.h>

// One row of a snapshot: pid, session, identity, the parent's identity. An
// identity is never given to another process, as a pid may be.
enum { ROW = 4 };

#ifdef _WIN32
int32_t rollcall_launch(char *cmd, char *dir, char *log, char *more) { return -1; }
int32_t rollcall_exited(int32_t pid) { return 1; }
int32_t rollcall_reap(int32_t pid, int64_t *out) { return 1; }
void *rollcall_tree(int32_t root) { return NULL; }
int32_t rollcall_living(void *tree, int64_t *rows, int32_t cap) { return 0; }
void rollcall_find_marked(void *tree, char *mark) {}
void rollcall_forget(void *tree) {}
int32_t rollcall_args(int32_t pid, char *buf, int32_t cap) { return 0; }
void rollcall_kill(int32_t pid, int32_t force) {}
int32_t rollcall_mkdtemp(char *path) { return 0; }
double rollcall_busy(void) { return 0; }

#else
#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <signal.h>
#include <spawn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/resource.h>
#include <sys/wait.h>
#include <unistd.h>

extern char **environ;

int32_t rollcall_mkdtemp(char *path) { return mkdtemp(path) != NULL; }

// This process's environment with `more`, "K=V" entries each ended by a NUL
// and the last by two, laid over it.
static char **merged(char *more) {
  size_t n = 0;
  while (environ[n]) n++;
  for (char *m = more; *m; m += strlen(m) + 1) n++;
  char **env = calloc(n + 1, sizeof *env);
  if (!env) return NULL;
  n = 0;
  for (char **p = environ; *p; p++) {
    size_t key = strcspn(*p, "=") + 1;
    char *m = more;
    while (*m && strncmp(*p, m, key)) m += strlen(m) + 1;
    if (!*m) env[n++] = *p;
  }
  for (char *m = more; *m; m += strlen(m) + 1) env[n++] = m;
  return env;
}

// Starts `cmd` in a session of its own, without a terminal: a program that
// asks for a password fails at once instead of waiting. Answers its pid, or
// minus the error.
int32_t rollcall_launch(char *cmd, char *dir, char *log, char *more) {
  char *argv[] = {"/bin/sh", "-c", cmd, NULL};
  char **env = merged(more);
  if (!env) return -ENOMEM;
  posix_spawn_file_actions_t files;
  posix_spawnattr_t attr;
  posix_spawn_file_actions_init(&files);
  posix_spawnattr_init(&attr);
  // The async runtime blocks and catches signals; the check must not
  // inherit that.
  sigset_t none, all;
  sigemptyset(&none);
  sigfillset(&all);
  sigdelset(&all, SIGKILL);
  sigdelset(&all, SIGSTOP);
  posix_spawnattr_setsigmask(&attr, &none);
  posix_spawnattr_setsigdefault(&attr, &all);
  short flags = POSIX_SPAWN_SETSID | POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_SETSIGDEF;
#ifdef __APPLE__
  flags |= POSIX_SPAWN_CLOEXEC_DEFAULT;
#endif
  posix_spawnattr_setflags(&attr, flags);
  // The log is opened before the change of directory, so a relative one is
  // relative to this process.
  int rc = posix_spawn_file_actions_addopen(&files, 0, "/dev/null", O_RDONLY, 0);
  if (!rc) rc = posix_spawn_file_actions_addopen(&files, 1, log, O_CREAT | O_WRONLY | O_TRUNC | O_APPEND, 0600);
  if (!rc) rc = posix_spawn_file_actions_adddup2(&files, 1, 2);
  // The name POSIX gave it since is missing before macOS 26.
#pragma GCC diagnostic push
#pragma GCC diagnostic ignored "-Wdeprecated-declarations"
  if (!rc) rc = posix_spawn_file_actions_addchdir_np(&files, dir);
#pragma GCC diagnostic pop
  pid_t pid = 0;
  if (!rc) rc = posix_spawn(&pid, argv[0], &files, &attr, argv, env);
  posix_spawn_file_actions_destroy(&files);
  posix_spawnattr_destroy(&attr);
  free(env);
  return rc ? -rc : pid;
}

// Whether the child has ended. It stays unreaped, so its number, which
// names its session, cannot go to a stranger.
int32_t rollcall_exited(int32_t pid) {
  siginfo_t info = {0};
  int rc = waitid(P_PID, pid, &info, WEXITED | WNOHANG | WNOWAIT);
  return rc ? errno != EINTR : info.si_pid == pid;
}

// `out`: the exit code, 128 and the signal's number for one a signal ended,
// then the CPU microseconds of the child and of all it waited for.
int32_t rollcall_reap(int32_t pid, int64_t *out) {
  int status;
  struct rusage u;
  if (wait4(pid, &status, WNOHANG, &u) != pid) return 0;
  out[0] = WIFSIGNALED(status) ? 128 + WTERMSIG(status) : WEXITSTATUS(status);
  out[1] = (u.ru_utime.tv_sec + u.ru_stime.tv_sec) * 1000000LL +
           u.ru_utime.tv_usec + u.ru_stime.tv_usec;
  return 1;
}

void rollcall_kill(int32_t pid, int32_t force) {
  if (pid > 1) kill(pid, force ? SIGKILL : SIGTERM);
}

double rollcall_busy(void) {
  double load;
  long cores = sysconf(_SC_NPROCESSORS_ONLN);
  return getloadavg(&load, 1) == 1 && cores > 0 ? load / cores : 0;
}

#ifdef __APPLE__
#include <libproc.h>
#include <sys/event.h>
#include <sys/sysctl.h>

// PROC_PIDUNIQIDENTIFIERINFO of XNU's sys/proc_info_private.h. The parent
// stays the one that forked, even once it has ended.
enum { IDENTITY = 17 };
struct identity {
  uint8_t uuid[16];
  uint64_t own, parent;
  uint64_t more[3];
};

// Every live process, zombies aside. Answers how many, more than `cap` when
// they did not fit, 0 when the system would not say.
static int snapshot(int64_t *rows, int32_t cap) {
  int *pids = malloc(cap * sizeof *pids);
  if (!pids) return 0;
  int all = proc_listallpids(pids, cap * sizeof *pids), n = 0;
  for (int i = 0; i < all && all < cap; i++) {
    struct identity id;
    // Another user's process does not say. It is none that a check started.
    if (proc_pidinfo(pids[i], IDENTITY, 0, &id, sizeof id) != sizeof id) continue;
    int64_t *row = rows + ROW * n++;
    row[0] = pids[i];
    row[1] = getsid(pids[i]);
    row[2] = id.own;
    row[3] = id.parent;
  }
  free(pids);
  return all < cap ? n : cap + 1;
}

// The kernel's copy of what `pid` was started with: argc, the program, its
// arguments, its environment. The caller frees it. `end` is one past it.
static char *started(int pid, char **end) {
  int mib[] = {CTL_KERN, KERN_PROCARGS2, pid};
  int max;
  size_t size = sizeof max;
  if (sysctlbyname("kern.argmax", &max, &size, NULL, 0)) return NULL;
  char *buf = malloc(max);
  size = max;
  if (buf && (sysctl(mib, 3, buf, &size, NULL, 0) || size <= sizeof(int))) {
    free(buf);
    return NULL;
  }
  *end = buf + size;
  return buf;
}

// Past `count` strings from `p`.
static char *skip(char *p, char *end, int count) {
  while (count-- > 0 && p < end) {
    char *nul = memchr(p, 0, end - p);
    p = nul ? nul + 1 : end;
  }
  return p;
}

// Copies the program `pid` runs, its path, then its arguments, a NUL after
// each. Answers the length.
int32_t rollcall_args(int32_t pid, char *buf, int32_t cap) {
  char *end, *all = started(pid, &end);
  if (!all) return 0;
  int argc;
  memcpy(&argc, all, sizeof argc);
  char *program = all + sizeof argc, *from = skip(program, end, 1);
  long path = from - program;
  // The kernel pads the path with more than one NUL.
  while (from < end && !*from) from++;
  long n = skip(from, end, argc) - from;
  if (path > cap) path = cap;
  if (n > cap - path) n = cap - path;
  memcpy(buf, program, path);
  memcpy(buf + path, from, n);
  n += path;
  free(all);
  return (int32_t)n;
}

// macOS shows the environment of any program but its own.
static int marked(int32_t pid, char *mark) {
  char *end, *all = started(pid, &end);
  if (!all) return 0;
  int argc;
  memcpy(&argc, all, sizeof argc);
  char *from = skip(all + sizeof argc, end, 1);
  while (from < end && !*from) from++;
  from = skip(from, end, argc);
  int found = memmem(from, end - from, mark, strlen(mark)) != NULL;
  free(all);
  return found;
}

#else
#include <dirent.h>

static size_t slurp(int pid, const char *what, char *buf, size_t cap) {
  char path[64];
  snprintf(path, sizeof path, "/proc/%d/%s", pid, what);
  FILE *f = fopen(path, "r");
  if (!f) return 0;
  size_t n = fread(buf, 1, cap, f);
  fclose(f);
  return n;
}

static int snapshot(int64_t *rows, int32_t cap) {
  DIR *dir = opendir("/proc");
  if (!dir) return 0;
  int n = 0;
  struct dirent *ent;
  while ((ent = readdir(dir))) {
    int pid = atoi(ent->d_name);
    char stat[1024], state;
    size_t size = pid > 0 ? slurp(pid, "stat", stat, sizeof stat - 1) : 0;
    stat[size] = 0;
    // The second field, the name, may itself hold spaces and parentheses.
    char *rest = strrchr(stat, ')');
    long long ppid, session, birth;
    if (!rest || sscanf(rest + 1, " %c %lld %*d %lld %*d %*d %*u %*u %*u %*u %*u"
                        " %*u %*u %*d %*d %*d %*d %*d %*d %lld",
                        &state, &ppid, &session, &birth) != 4) continue;
    if (state == 'Z' || state == 'X') continue;
    if (n < cap) {
      int64_t *row = rows + ROW * n;
      row[0] = pid;
      row[1] = session;
      // A pid has at most 22 bits.
      row[2] = birth << 22 | pid;
      row[3] = ppid;
    }
    n++;
  }
  closedir(dir);
  for (int i = 0; i < n && n <= cap; i++) {
    int64_t *row = rows + ROW * i, parent = 0;
    for (int j = 0; j < n && !parent; j++)
      if (rows[ROW * j] == row[3]) parent = rows[ROW * j + 2];
    row[3] = parent;
  }
  return n;
}

int32_t rollcall_args(int32_t pid, char *buf, int32_t cap) {
  char path[64];
  snprintf(path, sizeof path, "/proc/%d/exe", pid);
  ssize_t n = readlink(path, buf, cap - 1);
  if (n < 0) n = 0;
  buf[n++] = 0;
  return (int32_t)(n + slurp(pid, "cmdline", buf + n, cap - n));
}

static int marked(int32_t pid, char *mark) {
  enum { MOST = 1 << 20 };
  char *env = malloc(MOST);
  if (!env) return 0;
  size_t n = slurp(pid, "environ", env, MOST);
  int found = memmem(env, n, mark, strlen(mark)) != NULL;
  free(env);
  return found;
}
#endif

// A shell started here, and the identity of every process ever seen among
// those it started, in a table of open addresses.
typedef struct {
  pthread_mutex_t lock;
  pthread_t follower;
  int root, forks, following;
  int64_t *seen;
  size_t size, used;
} Tree;

static int64_t *slot(Tree *t, int64_t id) {
  size_t at = (uint64_t)id * 0x9E3779B97F4A7C15u >> 20 & (t->size - 1);
  while (t->seen[at] && t->seen[at] != id) at = (at + 1) & (t->size - 1);
  return t->seen + at;
}

static int has(Tree *t, int64_t id) { return id && *slot(t, id); }

static void add(Tree *t, int pid, int64_t id);

static void insert(Tree *t, int64_t id) {
  if (t->used * 2 >= t->size) {
    int64_t *old = t->seen, *grown = calloc(t->size * 2, sizeof *grown);
    size_t size = t->size;
    // Without memory the table fills up to its last free place.
    if (grown) {
      t->seen = grown;
      t->size *= 2;
      for (size_t i = 0; i < size; i++)
        if (old[i]) *slot(t, old[i]) = old[i];
      free(old);
    } else if (t->used + 1 >= t->size) return;
  }
  *slot(t, id) = id;
  t->used++;
}

#ifdef __APPLE__
static void add_children(Tree *t, int pid) {
  int pids[1024];
  int n = proc_listpids(PROC_PPID_ONLY, pid, pids, sizeof pids) / (int)sizeof *pids;
  for (int i = 0; i < n; i++) {
    struct identity id;
    if (pids[i] > 1 && proc_pidinfo(pids[i], IDENTITY, 0, &id, sizeof id) == sizeof id)
      add(t, pids[i], id.own);
  }
}

// The kernel says when a process of the tree forks, so that one which forks
// and ends at once is known before it is gone.
static void *follow(void *tree) {
  Tree *t = tree;
  struct kevent e;
  for (;;) {
    int n = kevent(t->forks, NULL, 0, &e, 1, NULL);
    if (n < 0 && errno == EINTR) continue;
    if (n < 1 || e.filter == EVFILT_USER) return NULL;
    pthread_mutex_lock(&t->lock);
    add_children(t, (int)e.ident);
    pthread_mutex_unlock(&t->lock);
  }
}
#endif

static void add(Tree *t, int pid, int64_t id) {
  if (has(t, id)) return;
  insert(t, id);
#ifdef __APPLE__
  struct kevent e;
  EV_SET(&e, pid, EVFILT_PROC, EV_ADD | EV_CLEAR, NOTE_FORK, 0, NULL);
  // What it forked before this, no event tells.
  if (!kevent(t->forks, &e, 1, NULL, 0, NULL)) add_children(t, pid);
#else
  (void)pid;
#endif
}

Tree *rollcall_tree(int32_t root) {
  Tree *t = calloc(1, sizeof *t);
  if (!t) return NULL;
  t->root = root;
  t->size = 1024;
  t->seen = calloc(t->size, sizeof *t->seen);
  if (!t->seen) {
    free(t);
    return NULL;
  }
  pthread_mutex_init(&t->lock, NULL);
#ifdef __APPLE__
  t->forks = kqueue();
  struct kevent stop;
  EV_SET(&stop, 0, EVFILT_USER, EV_ADD, 0, 0, NULL);
  if (!kevent(t->forks, &stop, 1, NULL, 0, NULL))
    t->following = !pthread_create(&t->follower, NULL, follow, t);
  struct identity id;
  pthread_mutex_lock(&t->lock);
  if (proc_pidinfo(root, IDENTITY, 0, &id, sizeof id) == sizeof id) add(t, root, id.own);
  pthread_mutex_unlock(&t->lock);
#endif
  return t;
}

void rollcall_forget(Tree *t) {
#ifdef __APPLE__
  if (t->following) {
    struct kevent stop;
    EV_SET(&stop, 0, EVFILT_USER, 0, NOTE_TRIGGER, 0, NULL);
    kevent(t->forks, &stop, 1, NULL, 0, NULL);
    pthread_join(t->follower, NULL);
  }
  close(t->forks);
#endif
  pthread_mutex_destroy(&t->lock);
  free(t->seen);
  free(t);
}

// The tree's live processes: those in the shell's session and those a
// process of the tree started. Answers as `snapshot` does.
int32_t rollcall_living(Tree *t, int64_t *rows, int32_t cap) {
  int n = snapshot(rows, cap), kept = 0;
  if (n > cap) return n;
  pthread_mutex_lock(&t->lock);
  for (size_t before = t->used + 1; before != t->used;) {
    before = t->used;
    for (int64_t *r = rows; r < rows + ROW * n; r += ROW)
      if (r[1] == t->root || has(t, r[3])) add(t, (int)r[0], r[2]);
  }
  for (int i = 0; i < n; i++)
    if (has(t, rows[ROW * i + 2])) memmove(rows + ROW * kept++, rows + ROW * i, ROW * sizeof *rows);
  pthread_mutex_unlock(&t->lock);
  return kept;
}

// Adds those that slipped away unseen and still carry `mark` in their
// environment. macOS hides that of its own programs, so it replaces nothing.
void rollcall_find_marked(Tree *t, char *mark) {
  enum { CAP = 16384 };
  int64_t *rows = malloc(CAP * ROW * sizeof *rows);
  if (!rows) return;
  int n = snapshot(rows, CAP);
  for (int i = 0; i < n && n <= CAP; i++)
    if (marked((int)rows[ROW * i], mark)) {
      pthread_mutex_lock(&t->lock);
      add(t, (int)rows[ROW * i], rows[ROW * i + 2]);
      pthread_mutex_unlock(&t->lock);
    }
  free(rows);
}
#endif
