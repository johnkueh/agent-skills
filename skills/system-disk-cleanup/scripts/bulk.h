#include <sys/attr.h>
#include <sys/vnode.h>
#include <sys/stat.h>
#include <sys/mount.h>
#include <fcntl.h>
#include <unistd.h>
#include <errno.h>
#include <stdlib.h>
#include <string.h>
#include <dirent.h>

typedef struct {
    const char *name;
    uint64_t logical, allocated, exclusive, inode, clone;
    int64_t modified;
    int directory, links, unknown, offline;
} LensEntry;

typedef struct {
    int fd, left, pos, fallback;
    DIR *dir;
    unsigned char data[65536];
} LensReader;

static inline LensReader *lensOpen(const char *path, dev_t device) {
    int fd = open(path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW_ANY | O_CLOEXEC);
    if (fd < 0) return NULL;
    struct stat st;
    if (fstat(fd,&st)) {
        close(fd);
        return NULL;
    }
    if (st.st_dev != device) {
        close(fd);
        errno = EXDEV;
        return NULL;
    }
    LensReader *r = malloc(sizeof(*r));
    if (!r) { close(fd); return NULL; }
    r->fd = fd;
    r->pos = 0;
    r->dir = NULL;
    r->left = 0;
    r->fallback = 0;
    return r;
}

static inline void lensClose(LensReader *r) {
    if (r->dir) closedir(r->dir);
    else close(r->fd);
    free(r);
}

static inline int lensNext(LensReader *r, LensEntry *e) {
    memset(e,0,sizeof(*e));
    for (;;) {
        if (r->fallback) {
            errno = 0;
            struct dirent *d = readdir(r->dir);
            if (!d) return errno ? -1 : 0;
            if (!strcmp(d->d_name,".") || !strcmp(d->d_name,"..")) continue;
            struct stat st;
            if (fstatat(r->fd,d->d_name,&st,AT_SYMLINK_NOFOLLOW)) return -2;
            if (!S_ISREG(st.st_mode) && !S_ISDIR(st.st_mode)) continue;
            e->name = d->d_name;
            e->directory = S_ISDIR(st.st_mode);
            e->links = st.st_nlink;
            e->inode = st.st_ino;
            e->modified = st.st_mtimespec.tv_sec;
            e->logical = st.st_size;
            e->allocated = st.st_blocks * 512;
            e->unknown = 1;
            e->offline = !!(st.st_flags & SF_DATALESS);
            return 1;
        }
        struct attrlist a = {
            .bitmapcount=ATTR_BIT_MAP_COUNT,
            .commonattr=ATTR_BULK_REQUIRED|ATTR_CMN_ERROR|ATTR_CMN_OBJTYPE|ATTR_CMN_MODTIME|ATTR_CMN_FLAGS|ATTR_CMN_FILEID,
            .fileattr=ATTR_FILE_LINKCOUNT|ATTR_FILE_TOTALSIZE|ATTR_FILE_ALLOCSIZE,
            .forkattr=ATTR_CMNEXT_PRIVATESIZE|ATTR_CMNEXT_CLONEID
        };
        if (r->left == 0) {
            int n=getattrlistbulk(r->fd,&a,r->data,sizeof(r->data),FSOPT_ATTR_CMN_EXTENDED);
            if (!n) return 0;
            if (n<0) {
                if (r->pos || !(r->dir=fdopendir(r->fd))) return -1;
                r->fallback=1;
                continue;
            }
            r->pos=0;
            r->left=n;
        }
        unsigned char *p = r->data+r->pos;
        uint32_t len;
        memcpy(&len,p,4);
        if (len<24 || len>sizeof(r->data)-r->pos) return -1;
        r->pos+=len;
        r->left--;
        attribute_set_t set;
        memcpy(&set,p+4,sizeof(set));
        if ((set.commonattr & ATTR_CMN_ERROR) || set.commonattr != (a.commonattr & ~ATTR_CMN_ERROR) || len<64) return -2;
        attrreference_t ref;
        memcpy(&ref,p+24,8);
        if (ref.attr_dataoffset<0 || 24ULL+ref.attr_dataoffset+ref.attr_length>len || !ref.attr_length) return -2;
        e->name=(const char*)p+24+ref.attr_dataoffset;
        if (e->name[ref.attr_length-1]!=0) return -2;
        uint32_t kind,flags;
        memcpy(&kind,p+32,4);
        memcpy(&flags,p+52,4);
        if (kind!=VDIR && kind!=VREG) continue;
        e->directory=kind==VDIR;
        e->offline=!!(flags & SF_DATALESS);
        memcpy(&e->modified,p+36,8);
        memcpy(&e->inode,p+56,8);
        if (e->directory) return 1;
        if (set.fileattr!=a.fileattr || len<84) return -2;
        memcpy(&e->links,p+64,4);
        memcpy(&e->logical,p+68,8);
        memcpy(&e->allocated,p+76,8);
        if ((set.forkattr & ATTR_CMNEXT_PRIVATESIZE) && len>=92) memcpy(&e->exclusive,p+84,8);
        else e->unknown=1;
        if (set.forkattr==a.forkattr && len>=100) memcpy(&e->clone,p+92,8);
        return 1;
    }
}
