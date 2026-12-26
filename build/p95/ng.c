// 8-word phrase counts over transcript JSON ([{"k": .., "sents": [{"text": ..}]}], ascii-escaped).
//   ng emit <file.json> <out.bin> <keys.txt>             every phrase: u64 hash, u32 episode, u32 sentence of its last word
//   ng scan <sorted unique u64 hashes> <out.bin> <keys.txt> <file.json>…   for each query phrase, each episode that says it (once): u32 q, u32 ep
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <fcntl.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>
#ifndef N
#define N 8
#endif
typedef uint64_t u64; typedef uint32_t u32;
static u64 mix(u64 x){x^=x>>33;x*=0xff51afd7ed558ccdULL;x^=x>>33;x*=0xc4ceb9fe1a85ec53ULL;x^=x>>33;return x;}
static u64 *tab; static u32 *ti,*last; static u64 mask; static FILE *out,*keys; static int emit; static u32 ep=0;
static u64 w[N]; static int nw=0; static u32 sent=0;
static inline void word(u64 h){ w[nw%N]=h; nw++; if(nw<N) return; u64 g=0; for(int i=0;i<N;i++) g=mix(g*31+w[(nw+i)%N]); if(!g) g=1;
  if(emit){ fwrite(&g,8,1,out); u32 e=ep-1; fwrite(&e,4,1,out); fwrite(&sent,4,1,out); return; }
  for(u64 p=g&mask; tab[p]; p=(p+1)&mask) if(tab[p]==g){ u32 q=ti[p]; if(last[q]!=ep){ last[q]=ep; u32 r[2]={q,ep-1}; fwrite(r,4,2,out);} return; } }
static void file(const char*path){ int fd=open(path,O_RDONLY); struct stat st; if(fd<0||fstat(fd,&st)){perror(path);exit(1);} size_t n=st.st_size;
  const char*b=mmap(0,n,PROT_READ,MAP_PRIVATE,fd,0); madvise((void*)b,n,MADV_SEQUENTIAL); size_t i=0;
  while(i+9<n){ const char*q=memchr(b+i,'"',n-i-8); if(!q) break; i=q-b;
    if(!memcmp(b+i,"\"k\": \"",6)){ i+=6; size_t s=i; while(b[i]!='"') i++; fprintf(keys,"%.*s\n",(int)(i-s),b+s); i++; ep++; nw=0; sent=(u32)-1; continue; }
    if(!memcmp(b+i,"\"text\": \"",9)){ i+=9; sent++; u64 h=0; int c=0;
      for(;;){ unsigned char ch=b[i]; if(ch=='"') break;
        if(ch=='\\'){ if(b[i+1]=='u'){ if(!memcmp(b+i+2,"2019",4)){ i+=6; continue; } i+=6; } else i+=2; if(c){word(h);h=0;c=0;} continue; }
        if(ch>='A'&&ch<='Z') ch+=32;
        if((ch>='a'&&ch<='z')||(ch>='0'&&ch<='9')){ h=mix(h*131+ch); c=1; } else if(ch!='\''&&c){ word(h); h=0; c=0; }
        i++; }
      if(c) word(h); i++; continue; }
    i++; while(i<n&&b[i]!='"'){ if(b[i]=='\\') i++; i++; } i++; }
  munmap((void*)b,n); close(fd); }
int main(int a,char**v){ emit=!strcmp(v[1],"emit"); if(emit){ out=fopen(v[3],"wb"); keys=fopen(v[4],"w"); file(v[2]); }
  else { FILE*f=fopen(v[2],"rb"); fseek(f,0,SEEK_END); u64 m=ftell(f)/8; rewind(f); u64 cap=1; while(cap<m*2) cap<<=1; mask=cap-1; tab=calloc(cap,8); ti=malloc(cap*4); last=calloc(m,4);
    for(u64 i=0;i<m;i++){ u64 g; fread(&g,8,1,f); u64 p=g&mask; while(tab[p]) p=(p+1)&mask; tab[p]=g; ti[p]=(u32)i; } fclose(f);
    out=fopen(v[3],"wb"); keys=fopen(v[4],"w"); setvbuf(out,0,_IOFBF,1<<22); for(int i=5;i<a;i++) file(v[i]); }
  fclose(out); fclose(keys); return 0; }
