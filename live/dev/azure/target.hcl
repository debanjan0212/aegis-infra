# A dev cluster on Azure. State goes to an Azure storage account.
locals {
  name    = "aegis-dev"
  region  = "centralindia"
  backend = "azurerm"
}
