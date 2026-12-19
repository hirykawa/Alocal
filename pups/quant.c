// Pack of Pups base-3 decoding, normalized Walsh-Hadamard transform and GGML Q4_0.
// Compiled for wasm32 so both platforms run the same offline converter.
typedef unsigned char u8;
typedef unsigned short u16;
typedef unsigned int u32;
typedef union {float f; u32 u;} bits;
static float f16(u16 x) {
    int e=(x>>10)&31;
    bits b={.u=((x&32768)<<16)|((e+112)<<23)|((x&1023)<<13)};
    return e ? b.f : (x&1023)*0x1p-24f;
}
static u16 half(float v) {
    bits b={.f=v};
    u32 x=b.u&0x7fffffff, s=(b.u>>16)&0x8000;
    if (x<0x38800000) return s|(int)(__builtin_fabsf(v)*0x1p24f+0.5f);
    return s|((x-0x38000000+4096)>>13);
}
static int trit(u8 *src,int i) {
    static const int power[]={1,3,9,27,81};
    return (src[i/5]/power[i%5])%3-1;
}
void lookup(u8 *src,u8 *out,int rows) {
    u8 *scales=src+(rows*128+4)/5;
    for(int i=0;i<rows*128;i+=32){
        int s=(i/128)*2;
        *out++=scales[s]; *out++=scales[s+1];
        for(int j=0;j<16;j++)*out++=(8+trit(src,i+j))|((8+trit(src,i+j+16))<<4);
    }
}
static void quant(float *w,u8 *out) {
    float peak=0;
    for(int j=0;j<32;j++)if(__builtin_fabsf(w[j])>__builtin_fabsf(peak))peak=w[j];
    float d=peak*(-0.125f), inv=d?1/d:0;
    u16 h=half(d);
    out[0]=h;out[1]=h>>8;
    for(int j=0;j<16;j++){
        int a=w[j]*inv+8.5f,b=w[j+16]*inv+8.5f;
        out[j+2]=(a>15?15:a)|((b>15?15:b)<<4);
    }
}
// Each shard contains 64 experts. Split the two projections directly into their final regions.
void expert(u8 *src,u8 *steps,u16 *scales,float *sign,float *levels,u8 *out,int width,int count) {
    float w[512],table[4][5];
    for(int c=0;c<4;c++)for(int n=0;n<=4;n++) {
        float step=1+levels[c]/__builtin_sqrtf(n?n:1);
        table[c][n]=(step<.125f?.125f:step>2?2:step)*0.04419417382415922f;
    }
    for(int i=0;i<count;i+=512){
        for(int j=0;j<512;j+=4){
            int at=i+j, n=0;
            for(int k=0;k<4;k++){
                int t=trit(src,at+k);
                w[j+k]=t*sign[(at+k)%width];
                n+=t!=0;
            }
            int code=(steps[at/16]>>((at/4%4)*2))&3;
            float d=f16(scales[at/256])*table[code][n];
            for(int k=0;k<4;k++)w[j+k]*=d;
        }
        for(int m=1;m<512;m*=2)for(int j=0;j<512;j+=2*m)for(int k=j;k<j+m;k++){
            float a=w[k],b=w[k+m];w[k]=a+b;w[k+m]=a-b;
        }
        int pos=i;
        if(width==2048)pos=(i/2097152)*1048576+(i%1048576)+((i/1048576)%2)*(count/2);
        for(int j=0;j<512;j+=32)quant(w+j,out+(pos+j)/32*18);
    }
}
