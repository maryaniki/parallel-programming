#include <iostream>
#include <fstream>
#include <vector>
#include <cstdlib>
#include <iomanip>
#include <chrono>
#include <cmath>
#include <algorithm>
#include <cuda_runtime.h>

__global__ void matrixMulKernel(const double* deviceMatrixA, const double* deviceMatrixB, double* deviceResult, int n)
{
    int row = blockIdx.y * blockDim.y + threadIdx.y;
    int col = blockIdx.x * blockDim.x + threadIdx.x;

    if (row < n && col < n)
    {
        double sum = 0.0;
        for (int k = 0; k < n; ++k)
        {
            sum += deviceMatrixA[row * n + k] * deviceMatrixB[k * n + col];
        }
        deviceResult[row * n + col] = sum;
    }
}



int main()
{
    int sizes[] = { 100, 200, 400, 600, 800, 1000 };

    int blockSizes[][2] = {
        { 8, 8 },
        { 16, 16 },
        { 32, 8 },
        { 8, 32 },
        { 32, 16 },
        { 16, 32 },
        { 32, 32 }
    };

    int blockCount = sizeof(blockSizes) / sizeof(blockSizes[0]);
    const int REPEATS = 5;

    std::ofstream results("/content/results.txt");

    if (!results.is_open())
    {
        std::cout << "Error opening results.txt" << std::endl;
        return 1;
    }

    results << "N\tBlockX\tBlockY\tGridX\tGridY\tCPU_Time(ms)\tGPU_Time(ms)\tSpeedup\tCorrect\n";

    for (int n : sizes)
    {
        std::vector<double> hostA(n * n);
        std::vector<double> hostB(n * n);
        std::vector<double> hostCPU(n * n, 0.0);
        std::vector<double> hostGPU(n * n, 0.0);

        for (int i = 0; i < n * n; ++i)
        {
            hostA[i] = (double)rand() / 1000;
            hostB[i] = (double)rand() / 1000;
        }



        auto cpuStart = std::chrono::high_resolution_clock::now();

        for (int i = 0; i < n; ++i)
        {
            for (int j = 0; j < n; ++j)
            {
                double sum = 0.0;
                for (int k = 0; k < n; ++k)
                {
                    sum += hostA[i * n + k] * hostB[k * n + j];
                }
                hostCPU[i * n + j] = sum;
            }
        }

        auto cpuStop = std::chrono::high_resolution_clock::now();
        double cpuTime = std::chrono::duration<double, std::milli>(cpuStop - cpuStart ).count();


        size_t matrixBytes = static_cast<size_t>(n) * n * sizeof(double);

        double *deviceA, *deviceB, *deviceC;

        cudaMalloc((void**)&deviceA, matrixBytes);
        cudaMalloc((void**)&deviceB, matrixBytes);
        cudaMalloc((void**)&deviceC, matrixBytes);

        cudaMemcpy(deviceA, hostA.data(), matrixBytes, cudaMemcpyHostToDevice);
        cudaMemcpy(deviceB, hostB.data(), matrixBytes, cudaMemcpyHostToDevice);

        for (int config = 0; config < blockCount; ++config)
        {
            int blockX = blockSizes[config][0];
            int blockY = blockSizes[config][1];

            dim3 threadsPerBlock(blockX, blockY);

            int gridX = (n + blockX - 1) / blockX;
            int gridY = (n + blockY - 1) / blockY;

            dim3 blocksPerGrid(gridX, gridY);

            cudaEvent_t start, stop;

            cudaEventCreate(&start);
            cudaEventCreate(&stop);

            matrixMulKernel<<<blocksPerGrid, threadsPerBlock>>>(deviceA, deviceB, deviceC, n);

            cudaDeviceSynchronize();

            cudaEventRecord(start);

            for (int r = 0; r < REPEATS; ++r)
            {
                matrixMulKernel<<<blocksPerGrid, threadsPerBlock>>>(deviceA, deviceB, deviceC, n);
            }

            cudaEventRecord(stop);
            cudaEventSynchronize(stop);

            float totalTime = 0.0f;
            cudaEventElapsedTime(&totalTime, start, stop);

            double gpuTime = totalTime / REPEATS;

            cudaMemcpy(hostGPU.data(), deviceC, matrixBytes, cudaMemcpyDeviceToHost);


            bool correct = true;
            for (int i = 0; i < n * n; ++i)
            {
                if (fabs(hostCPU[i] - hostGPU[i]) > 1e-9)
                {
                    correct = false;
                }
            }


            double speedup = cpuTime / gpuTime;


            results << n << "\t"
                    << blockX << "\t"
                    << blockY << "\t"
                    << blocksPerGrid.x << "\t"
                    << blocksPerGrid.y << "\t"
                    << std::fixed << std::setprecision(6)
                    << cpuTime << "\t"
                    << gpuTime << "\t"
                    << std::setprecision(3)
                    << speedup << "\t"
                    << (correct ? "YES" : "NO") << "\n";

            cudaEventDestroy(start);
            cudaEventDestroy(stop);
        }

        cudaFree(deviceA);
        cudaFree(deviceB);
        cudaFree(deviceC);
    }

    results.close();
    return 0;
}
