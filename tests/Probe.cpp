// Offscreen D3D11 geometry regression probe for B65. No game, plugins, or external assets.
#include <windows.h>
#include <d3d11.h>
#include <d3d12.h>
#include <d3d11on12.h>
#include <d3dcompiler.h>
#include <wrl/client.h>
#include <chrono>
#include <cstdio>
#include <vector>
#include <cstring>
#include <cstdlib>
#include <cstdint>
#include <algorithm>
using Microsoft::WRL::ComPtr;
#define MUST(expr) do {HRESULT hr_=(expr); if(FAILED(hr_)){std::printf("line=%d hr=0x%08lX\n",__LINE__,hr_);return 10;}}while(0)
struct V {float x,y; unsigned color;};
static_assert(sizeof(V)==12);
constexpr unsigned W=512, H=256, N=64, groups=32, count=groups*N;
static unsigned color(unsigned i,unsigned frame,unsigned pass) {
    unsigned val=i*0x137719u+frame*0x23CB39u+pass*0x76F1D1u;
    return 0xFF000000u | (val&0xFFFFFFu);
}
static void fill(V* data,unsigned part,unsigned frame,unsigned pass) {
    for(unsigned x=0;x<N;x++){
        // Permute positions and colors, with interior pixel centers away from edges.
        unsigned tx=(x+part*17+frame*13+pass*23)%N;
        float l=2.f*(tx*8+1)/W-1.f,r=l+12.f/W;
        float t=1.f-2.f*(part*8+1)/H,b=t-12.f/H;
        unsigned c=color(part*N+tx,frame,pass);
        V q[6]={{l,t,c},{r,t,c},{r,b,c},{l,t,c},{r,b,c},{l,b,c}};
        std::memcpy(data+x*6,q,sizeof q);
    }
}
int main(int argc,char**argv){
    unsigned frames=argc>1 ? std::clamp(std::atoi(argv[1]),1,384) : 48;
    const bool withSwap=argc>2 && std::strcmp(argv[2],"--swap")==0;
    ComPtr<IDXGIFactory> fac;
    MUST(CreateDXGIFactory(IID_PPV_ARGS(&fac)));
    ComPtr<IDXGIAdapter> gpu;DXGI_ADAPTER_DESC desc{};
    for(unsigned i=0;;++i){
        MUST(fac->EnumAdapters(i,gpu.ReleaseAndGetAddressOf()));
        MUST(gpu->GetDesc(&desc));
        if(desc.VendorId==0x8086 && desc.DeviceId==0xe222)break;
    }
    ComPtr<ID3D11Device> dev;ComPtr<ID3D11DeviceContext> ctx;
    D3D_FEATURE_LEVEL fl{};
    D3D_FEATURE_LEVEL levels[]={D3D_FEATURE_LEVEL_11_0};
    MUST(D3D11CreateDevice(gpu.Get(),D3D_DRIVER_TYPE_UNKNOWN,nullptr,0,levels,1,D3D11_SDK_VERSION,&dev,&fl,&ctx));
    ComPtr<ID3D11On12Device> mapped;
    HRESULT qi=dev.As(&mapped);
    std::printf("adapter=%04x:%04x level=%x QI11on12=%08lx D3D11On12=%d D3D12Core=%d igd10umt64xe=%d\n",
        desc.VendorId,desc.DeviceId,fl,qi,GetModuleHandleW(L"d3d11on12.dll")!=nullptr,
        GetModuleHandleW(L"d3d12core.dll")!=nullptr,GetModuleHandleW(L"igd10umt64xe.dll")!=nullptr);
    std::fflush(stdout);
    // Exercise the older DXGI swap chain API imported by the client, but
    // keep our private test window hidden, off the taskbar and windowed.
    HWND win=nullptr;
    ComPtr<IDXGISwapChain> chain;
    ComPtr<ID3D11Texture2D> back;
    if(withSwap){
        win=CreateWindowExW(WS_EX_TOOLWINDOW|WS_EX_NOACTIVATE,L"STATIC",L"Arc offscreen test",
            WS_POPUP,0,0,W,H,nullptr,nullptr,GetModuleHandleW(nullptr),nullptr);
        if(!win)return 11;
        DXGI_SWAP_CHAIN_DESC sd={};
        sd.BufferDesc.Width=W;sd.BufferDesc.Height=H;sd.BufferDesc.Format=DXGI_FORMAT_R8G8B8A8_UNORM;
        sd.BufferCount=2;sd.SampleDesc.Count=1;sd.BufferUsage=DXGI_USAGE_RENDER_TARGET_OUTPUT;
        sd.OutputWindow=win;sd.Windowed=TRUE;sd.SwapEffect=DXGI_SWAP_EFFECT_DISCARD;
        MUST(fac->CreateSwapChain(dev.Get(),&sd,&chain));
        MUST(chain->GetBuffer(0,IID_PPV_ARGS(&back)));
    }
    static const char src[]=R"(
struct VSOut {float4 pos:SV_Position; nointerpolation float4 col:COLOR0;};
VSOut vs(float2 p:POSITION,float4 c:COLOR0) {VSOut o; o.pos=float4(p,0.5,1); o.col=c; return o;}
float4 ps(VSOut i):SV_Target {return i.col;}
)";
    ComPtr<ID3DBlob> vb,pb;
    MUST(D3DCompile(src,sizeof(src)-1,nullptr,nullptr,nullptr,"vs","vs_5_0",0,0,&vb,nullptr));
    MUST(D3DCompile(src,sizeof(src)-1,nullptr,nullptr,nullptr,"ps","ps_5_0",0,0,&pb,nullptr));
    ComPtr<ID3D11VertexShader> vs;ComPtr<ID3D11PixelShader> ps;
    MUST(dev->CreateVertexShader(vb->GetBufferPointer(),vb->GetBufferSize(),nullptr,&vs));
    MUST(dev->CreatePixelShader(pb->GetBufferPointer(),pb->GetBufferSize(),nullptr,&ps));
    D3D11_INPUT_ELEMENT_DESC layout[]={{"POSITION",0,DXGI_FORMAT_R32G32_FLOAT,0,0,D3D11_INPUT_PER_VERTEX_DATA,0},
        {"COLOR",0,DXGI_FORMAT_R8G8B8A8_UNORM,0,8,D3D11_INPUT_PER_VERTEX_DATA,0}};
    ComPtr<ID3D11InputLayout> il;
    MUST(dev->CreateInputLayout(layout,2,vb->GetBufferPointer(),vb->GetBufferSize(),&il));
    D3D11_TEXTURE2D_DESC td={};td.Width=W;td.Height=H;td.MipLevels=td.ArraySize=td.SampleDesc.Count=1;
    td.Format=DXGI_FORMAT_R8G8B8A8_UNORM;td.BindFlags=D3D11_BIND_RENDER_TARGET;
    ComPtr<ID3D11Texture2D> target,screen;ComPtr<ID3D11RenderTargetView> view;
    MUST(dev->CreateTexture2D(&td,nullptr,&target));MUST(dev->CreateRenderTargetView(target.Get(),nullptr,&view));
    td.BindFlags=0;td.CPUAccessFlags=D3D11_CPU_ACCESS_READ;td.Usage=D3D11_USAGE_STAGING;
    MUST(dev->CreateTexture2D(&td,nullptr,&screen));
    constexpr unsigned bytes=sizeof(V)*6*count, chunk=bytes/groups;
    D3D11_BUFFER_DESC bd={};bd.ByteWidth=bytes;bd.BindFlags=D3D11_BIND_VERTEX_BUFFER;
    ComPtr<ID3D11Buffer> vertices,copy;
    MUST(dev->CreateBuffer(&bd,nullptr,&vertices));
    bd.BindFlags=0;bd.CPUAccessFlags=D3D11_CPU_ACCESS_READ;bd.Usage=D3D11_USAGE_STAGING;
    MUST(dev->CreateBuffer(&bd,nullptr,&copy));
    unsigned stride=sizeof(V),offset=0;
    ctx->IASetVertexBuffers(0,1,vertices.GetAddressOf(),&stride,&offset);
    ctx->IASetPrimitiveTopology(D3D11_PRIMITIVE_TOPOLOGY_TRIANGLELIST);ctx->IASetInputLayout(il.Get());
    ctx->VSSetShader(vs.Get(),nullptr,0);ctx->PSSetShader(ps.Get(),nullptr,0);
    ctx->OMSetRenderTargets(1,view.GetAddressOf(),nullptr);
    D3D11_VIEWPORT viewport={0,0,float(W),float(H),0,1};ctx->RSSetViewports(1,&viewport);
    std::vector<V> data(count*6);
    unsigned badFrames=0,badPixels=0,badBuffers=0,presents=0,occluded=0;
    auto start=std::chrono::steady_clock::now();
    for(unsigned f=0;f<frames;f++){
        float clear[]={0,0,0,0};ctx->ClearRenderTargetView(view.Get(),clear);
        for(unsigned part=0;part<groups;part++)fill(data.data()+part*N*6,part,f,0);
        ctx->UpdateSubresource(vertices.Get(),0,nullptr,data.data(),0,0);
        ctx->Draw(count*6,0);
        for(unsigned k=0;k<groups;k++){
            unsigned part=(k*7+f)%groups;
            auto buf=data.data()+part*N*6;
            fill(buf,part,f,1);
            D3D11_BOX box={part*chunk,0,0,(part+1)*chunk,1,1};
            ctx->UpdateSubresource(vertices.Get(),0,&box,buf,0,0);
            ctx->Draw(N*6,part*N*6);
        }
        ctx->CopyResource(copy.Get(),vertices.Get());
        if(withSwap){
            ctx->CopyResource(back.Get(),target.Get());
            ctx->CopyResource(screen.Get(),back.Get());
            HRESULT result=chain->Present(0,0);
            MUST(result);
            if(result==DXGI_STATUS_OCCLUDED)occluded++;else presents++;
        }else ctx->CopyResource(screen.Get(),target.Get());
        D3D11_MAPPED_SUBRESOURCE m{};
        MUST(ctx->Map(copy.Get(),0,D3D11_MAP_READ,0,&m));
        bool wrong=std::memcmp(m.pData,data.data(),bytes)!=0;
        ctx->Unmap(copy.Get(),0);badBuffers+=wrong;
        MUST(ctx->Map(screen.Get(),0,D3D11_MAP_READ,0,&m));
        unsigned diff=0;
        for(unsigned y=0;y<H;y++){
            const auto line=(const unsigned*)((const char*)m.pData+size_t(y)*m.RowPitch);
            for(unsigned x=0;x<W;x++){
                const bool inside=(x%8>=1&&x%8<=6&&y%8>=1&&y%8<=6);
                unsigned expected=inside?color(y/8*N+x/8,f,1):0;
                diff+=(line[x]!=expected);
            }
        }
        ctx->Unmap(screen.Get(),0);
        if(diff||wrong)badFrames++;
        badPixels+=diff;
    }
    MUST(dev->GetDeviceRemovedReason());
    auto ms=std::chrono::duration_cast<std::chrono::milliseconds>(std::chrono::steady_clock::now()-start).count();
    std::printf("frames=%u updates=%u pixels=%u badFrames=%u badBuffers=%u badPixels=%u elapsed=%lldms\n",
        frames,frames*(groups+1),frames*W*H,badFrames,badBuffers,badPixels,ms);
    std::printf("swap=%d presents=%u occluded=%u igc-default64=%d D3D11On12=%d igd10umt64xe=%d\n",
        int(withSwap),presents,occluded,GetModuleHandleW(L"igc-default64.dll")!=nullptr,
        GetModuleHandleW(L"d3d11on12.dll")!=nullptr,GetModuleHandleW(L"igd10umt64xe.dll")!=nullptr);
    back.Reset();chain.Reset();if(win)DestroyWindow(win);
    return badFrames?2:0;
}
