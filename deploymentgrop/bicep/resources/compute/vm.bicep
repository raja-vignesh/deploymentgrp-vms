param location string
param vnetName string = 'deploy-vnet'
@minValue(1)
@maxValue(10)
param numberOfVMs int = 2
param noOfSubnets int = 2
param subnetMask int = 24
var subnetNames array = [for i in range(0, noOfSubnets): 'subnet-${i}']
var ipNames array = [for i in range(0, noOfSubnets): 'ipforvm-${i}']

var vmNames array = [for i in range(0, numberOfVMs): 'win-vm-${i}']

@description('Username for the Virtual Machine.')
param adminUsername string = 'winadmin'

@description('Password for the Virtual Machine.')
@minLength(12)
@secure()
param adminPassword string = 'Admin12345678!'

resource networkSecurityGroup 'Microsoft.Network/networkSecurityGroups@2023-11-01' = {
  name: 'vm-nsg'
  location: location
  properties: {
    securityRules: [
      {
        name: 'allowrdp'
        properties: {
          description: 'rdp'
          protocol: '*'
          sourcePortRange: '*'
          destinationPortRange: '3389'
          sourceAddressPrefix: '*'
          destinationAddressPrefix: '*'
          access: 'Allow'
          priority: 100
          direction: 'Inbound'
        }
      }
      {
        name: 'allowhttp'
        properties: {
          description: 'httpl'
          protocol: 'Tcp'
          sourcePortRange: '*'
          destinationPortRange: '80'
          sourceAddressPrefix: '*'
          destinationAddressPrefix: '*'
          access: 'Allow'
          priority: 200
          direction: 'Inbound'
        }
      }
    ]
  }
}

resource virtualNetwork 'Microsoft.Network/virtualNetworks@2023-11-01' = {
  name: vnetName
  location: location
  properties: {
    addressSpace: {
      addressPrefixes: [
        '10.0.0.0/16'
      ]
    }
    subnets: [
      for i in range(0, noOfSubnets): {
        name: subnetNames[i]
        properties: {
          addressPrefix: '10.0.${i}.0/${subnetMask}'
          networkSecurityGroup: {
            id: networkSecurityGroup.id
          }
        }
      }
    ]
  }
}

resource publicIPAddress 'Microsoft.Network/publicIPAddresses@2023-11-01' = [
  for i in range(0, length(ipNames)): {
    name: ipNames[i]
    location: location
    sku: { name: 'Standard' }
    properties: {
      publicIPAllocationMethod: 'Static'
      dnsSettings: {
        domainNameLabel: '${toLower(vnetName)}-vm-${i}-${uniqueString(resourceGroup().id)}'
      }
    }
  }
]

resource networkInterface 'Microsoft.Network/networkInterfaces@2023-11-01' = [
  for i in range(0, numberOfVMs): {
    name: 'nic-${vmNames[i]}'
    location: location
    dependsOn: [virtualNetwork]
    properties: {
      ipConfigurations: [
        {
          name: 'ipconfig'
          properties: {
            privateIPAllocationMethod: 'Dynamic'
            publicIPAddress: {
              id: publicIPAddress[i].id
            }
            subnet: {
              id: '${virtualNetwork.id}/subnets/${subnetNames[i]}'
            }
          }
        }
      ]
    }
  }
]

resource windowsVM 'Microsoft.Compute/virtualMachines@2020-12-01' = [
  for i in range(0, numberOfVMs): {
    name: vmNames[i]
    location: location
    properties: {
      hardwareProfile: {
        vmSize: 'Standard_D2s_v3'
      }
      osProfile: {
        computerName: vmNames[i]
        adminUsername: adminUsername
        adminPassword: adminPassword
      }
      storageProfile: {
        imageReference: {
          publisher: 'MicrosoftWindowsServer'
          offer: 'WindowsServer'
          sku: '2022-datacenter-azure-edition'
          version: 'latest'
        }
        osDisk: {
          name: vmNames[i]
          caching: 'ReadWrite'
          createOption: 'FromImage'
        }
      }
      networkProfile: {
        networkInterfaces: [
          {
            id: networkInterface[i].id
          }
        ]
      }
    }
  }
]

// Custom Script Extension to install IIS and .NET 8.0
resource iisInstallExtension 'Microsoft.Compute/virtualMachines/extensions@2022-03-01' = [
  for i in range(0, numberOfVMs): {
    parent: windowsVM[i]
    name: 'InstallIISAndDotNet'
    location: location
    properties: {
      publisher: 'Microsoft.Compute'
      type: 'CustomScriptExtension'
      typeHandlerVersion: '1.10'
      autoUpgradeMinorVersion: true
      settings: {
        commandToExecute: 'powershell -ExecutionPolicy Unrestricted -Command "Enable-WindowsOptionalFeature -Online -FeatureName IIS-WebServerRole -All -NoRestart; Enable-WindowsOptionalFeature -Online -FeatureName IIS-WebServer -All -NoRestart; Enable-WindowsOptionalFeature -Online -FeatureName IIS-CommonHttpFeatures -All -NoRestart; Enable-WindowsOptionalFeature -Online -FeatureName IIS-ApplicationDevelopment -All -NoRestart; Enable-WindowsOptionalFeature -Online -FeatureName IIS-NetFxExtensibility45 -All -NoRestart; Enable-WindowsOptionalFeature -Online -FeatureName IIS-ASPNET45 -All -NoRestart; Enable-WindowsOptionalFeature -Online -FeatureName IIS-ManagementConsole -All -NoRestart; $dotnetUrl = \'https://download.visualstudio.microsoft.com/download/pr/751d3fcd-72db-4da2-b8d0-709c19442225/33cc492bde704bfd6d70a2f9109de3ea/dotnet-hosting-8.0.11-win.exe\'; $installerPath = \'$env:TEMP\\dotnet-hosting-8.0.exe\'; Invoke-WebRequest -Uri $dotnetUrl -OutFile $installerPath -UseBasicParsing; Start-Process -FilePath $installerPath -ArgumentList \'/install /quiet /norestart\' -Wait -NoNewWindow; Remove-Item $installerPath -Force; iisreset"'
      }
    }
    dependsOn: [
      windowsVM
    ]
  }
]

resource devOpsAgentExtension 'Microsoft.Compute/virtualMachines/extensions@2022-03-01' = [
  for i in range(0, numberOfVMs): {
    parent: windowsVM[i]
    name: 'DevOpsAgentExtension'
    location: location
    properties: {
      publisher: 'Microsoft.VisualStudio.Services'
      type: 'TeamServicesAgent'
      typeHandlerVersion: '1.0'
      autoUpgradeMinorVersion: true

      settings: {
        AzureDevOpsOrganizationUrl: 'https://dev.azure.com/az4001510/'
        TeamProject: 'AgileProject'
        DeploymentGroup: 'vmgroup'
        AgentName: 'appvm-${i}'
      }

      protectedSettings: {
        PATToken: 'NYlCBtcyPjUQACo3zRe0DZtZkQVGynTHg2D3h80wSDXkfZs9pdcoJQQJ99BKACAAAAA7FVdDAAASAZDOuwLa'
      }
    }

    dependsOn: [
      iisInstallExtension
    ]
  }
]
