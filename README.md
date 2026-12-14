# Welcome to my GPGPU Research Repo

This repo includes my work on Turbidity Meter Design through Monte Carlo simulations using MCX (Monte Carlo eXtreme), and a more focused study on Monte Carlo simulations.

## [Turbidity Meter Design](Turbidity-Meter-Design/)

Turbidity is a measure of the haziness of a fluid caused by particulates within the fluid. This report provides data on in silico measurements of photon scattering in turbid water. It uses Monte Carlo eXtreme (MCX) to simulate photon transport in media with varying turbidity levels. Our findings show the ideal detector geometry for various inherent optical properties (IOPs) and design restrictions when optimizing for sensitivity and detector irradiance.


<table>
  <tr>
    <td align="center" width="50%">
      <img src="TurbidityMeterStudy/MonteCarloProj/Figures/MonteCarlo_3.400_n_1.100_mua_0.002_mus_0.03.png" width="100%" alt="MC simulation, n=1.100, mua=0.002, mus=0.03"/>
      <br>
      <em>Figure 1: 2D Slice of MC simulation with high absorption coefficient as a demonstrative piece produced by MCX.</em>
    </td>
    <td align="center" width="50%">
      <img src="TurbidityMeterStudy\MonteCarloProj\Figures\MonteCarlo_3.400_n_1.100_mua_0.5_mus_0.03.png" width="100%" alt="Description of image 2"/>
      <br>
      <em>Figure 2: 2D Slice of MC simulation with low absorption coefficient as a demonstrative piece produced by MCX.</em>
    </td>
  </tr>
</table>

Results have been reported in an open source interactive tool: [Turbid Water: Off-Beam Detector Design Explorer](https://kaanvolkan05.github.io/TurbidWater)

<p align="center">
  <img src="TurbidityMeterStudy\MonteCarloProj\Random\MultiDistribution3(2).png" width="60%" alt="Alt text"/>
  <br>
  <em>Figure 1: Example plot from the interactive toolkit.</em>
</p>


## [Starter Guide](GPGPU_Starter/)

Instructional page for getting started with the GPGPU server.

## [Langevin and Fokker Planck Exploration](Lengevin/)

This section utilizes the GPGPU infrastructure to run a self made Monte Carlo simulation solving multidimentional optimization programs and ...

