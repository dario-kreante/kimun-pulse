import React, { createContext, useContext, useState, ReactNode } from 'react';

// Tipos para los datos de cada modal
interface ModalImprimirState {
  open: boolean;
  data?: any; // Puedes tipar según tus necesidades
}

// Estado robusto para el modal de agregar evento
export interface ModalAgregarEventoFormData {
  tipoEventoSeleccionado?: string;
  descripcion?: string;
  step?: 'seleccionar' | 'describir' | 'datos_sag' | 'confirmar';
  datosEspecificosSAG?: any;
  formularioSAGValido?: boolean;
  progresoModal?: any;
  loadingProgreso?: boolean;
  eventosValidosModal?: any;
  loadingEventosValidos?: boolean;
  isPostPaletizado?: boolean;
  modoEvento?: 'lote' | 'pallet';
  codigoPallet?: string;
  loading?: boolean;
  validacion?: any;
}

interface ModalAgregarEventoState {
  open: boolean;
  loteId?: string;
  loteActual?: any;
  formData?: ModalAgregarEventoFormData;
  eventoParaPallet?: { codigo: string; tipoEvento: string } | null;
  mostrarModalConfirmacion?: boolean;
}

interface UIContextType {
  modalImprimir: ModalImprimirState;
  setModalImprimir: React.Dispatch<React.SetStateAction<ModalImprimirState>>;
  modalAgregarEvento: ModalAgregarEventoState;
  setModalAgregarEvento: React.Dispatch<React.SetStateAction<ModalAgregarEventoState>>;
  // Puedes agregar más modals aquí
}

const UIContext = createContext<UIContextType | undefined>(undefined);

export const UIProvider = ({ children }: { children: ReactNode }) => {
  // Estado global para el modal de impresión de etiquetas
  const [modalImprimir, setModalImprimir] = useState<ModalImprimirState>({ open: false });
  // Estado global para el modal de agregar evento
  const [modalAgregarEvento, setModalAgregarEvento] = useState<ModalAgregarEventoState>({ open: false });

  // Puedes agregar más estados de modals aquí

  return (
    <UIContext.Provider value={{
      modalImprimir, setModalImprimir,
      modalAgregarEvento, setModalAgregarEvento,
      // ...otros modals
    }}>
      {children}
    </UIContext.Provider>
  );
};

export const useUI = () => {
  const context = useContext(UIContext);
  if (!context) {
    throw new Error('useUI must be used within a UIProvider');
  }
  return context;
}; 